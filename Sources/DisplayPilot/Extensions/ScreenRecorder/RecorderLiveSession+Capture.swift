@preconcurrency import AVFoundation
@preconcurrency import ScreenCaptureKit
import AppKit
import CoreMedia
import Foundation
import RecorderCapture
import RecorderCore
import VideoToolbox

extension RecorderLiveSession {
    func startCaptureSources() async throws {
        guard let receiver else { throw RecorderLiveSessionError.invalidState }
        receiver.resumeAccepting()
        let streamConfiguration = try ScreenCaptureKitConfigurationFactory.make(
            for: validatedConfiguration,
            queueDepth: 6
        )
        if case .region(_, let rect) = configuration.source {
            let scale = CGFloat(max(contentFilter.pointPixelScale, 1))
            let sourceX = CGFloat(rect.x) / scale
            let sourceY = CGFloat(rect.y) / scale
            let sourceWidth = CGFloat(rect.width) / scale
            let sourceHeight = CGFloat(rect.height) / scale
            streamConfiguration.sourceRect = CGRect(
                x: sourceX,
                y: sourceY,
                width: sourceWidth,
                height: sourceHeight
            )
        }
        let stream = SCStream(
            filter: contentFilter,
            configuration: streamConfiguration,
            delegate: receiver
        )
        try stream.addStreamOutput(receiver, type: .screen, sampleHandlerQueue: screenQueue)
        if configuration.capturesSystemAudio {
            try stream.addStreamOutput(receiver, type: .audio, sampleHandlerQueue: audioQueue)
        }
        if validatedConfiguration.encoding.microphoneDeviceID != nil {
            try stream.addStreamOutput(receiver, type: .microphone, sampleHandlerQueue: audioQueue)
        }
        // Make the optional camera ready before the screen establishes the
        // segment epoch. Otherwise a slow Continuity/external camera can leave
        // unexpected screen-only seconds after the visible countdown. Camera
        // pre-roll is discarded until the first screen frame starts the shared
        // timeline.
        try await cameraCapture?.start()
        try cameraCapture?.bindSynchronizationClock(to: receiver)
        guard state == .recording else { throw RecorderLiveSessionError.invalidState }
        self.stream = stream
        try await stream.startCapture()
        guard state == .recording else { throw RecorderLiveSessionError.invalidState }
        await cursorMonitor?.start()
        guard state == .recording else {
            await cursorMonitor?.stop()
            throw RecorderLiveSessionError.invalidState
        }
        displaySleepAssertion.acquire()
    }

    func stopCaptureSources() async throws {
        // Claim the stream before the first suspension. A simultaneous user
        // stop and stream/camera failure can then share camera/drain teardown
        // without issuing two stopCapture calls for the same SCStream.
        let streamToStop = stream
        let cameraToStop = cameraCapture
        stream = nil
        displaySleepAssertion.release()
        await cursorMonitor?.stop()
        // Stop the independent video sources together. Waiting for a slow
        // Continuity/external camera before stopping ScreenCaptureKit would
        // otherwise append an unexpected screen-only tail after pause/stop.
        let cameraStopTask = Task { await cameraToStop?.stop() }
        var stopFailure: (any Error)?
        if let streamToStop {
            do {
                try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
                    streamToStop.stopCapture { error in
                        if let error { continuation.resume(throwing: error) }
                        else { continuation.resume(returning: ()) }
                    }
                }
            } catch {
                stopFailure = error
            }
        }
        _ = await cameraStopTask.value
        // ScreenCaptureKit and AVFoundation deliver on independent queues.
        // Finalization must wait until every sample accepted before stop has
        // completed actor-side timeline and writer processing.
        await receiver?.suspendAndDrain()
        receiver?.setCameraSynchronizationClock(nil)
        if let stopFailure { throw stopFailure }
    }

    func consume(_ sample: CaptureMediaSample) async {
        // Buffers without a picture only report an unchanged screen.
        if sample.stream == .screen, CMSampleBufferGetImageBuffer(sample.sampleBuffer) == nil { return }
        await acquireSampleGate()
        defer { releaseSampleGate() }
        guard state == .recording, let writer else { return }
        do {
            if let retiringSegment, sample.presentationTimestamp < retiringSegment.boundary {
                try await retiringSegment.writer.append(sample)
                return
            }
            let timestamp = try CaptureMonotonicTimestamp(sample.presentationTimestamp)
            let timelineState = await timeline.currentState()
            if sample.stream == .screen {
                switch timelineState {
                case .idle:
                    guard let activeWorkspace else { throw RecorderLiveSessionError.invalidState }
                    _ = try await timeline.start(
                        id: activeWorkspace.timelineSegmentID,
                        at: timestamp
                    )
                case .paused:
                    guard let activeWorkspace else { throw RecorderLiveSessionError.invalidState }
                    _ = try await timeline.resume(
                        id: activeWorkspace.timelineSegmentID,
                        at: timestamp
                    )
                case .recording:
                    break
                case .stopped:
                    throw RecorderLiveSessionError.invalidState
                }
            } else if timelineState != .recording {
                // Screen is the master epoch. Mic/camera/system samples that
                // arrive first on their independent callback queues are stale
                // pre-roll and must not choose the shared writer start time.
                return
            }
            let mapped = try await timeline.map(timestamp, stream: sample.stream)
            // The screen track defines the final project duration. Audio and
            // camera callbacks may legally arrive later and must never make
            // the live HUD advertise media that the finalized video cannot
            // contain.
            if sample.stream == .screen {
                latestProjectMilliseconds = max(
                    latestProjectMilliseconds,
                    mapped.projectMilliseconds
                )
            }
            try await writer.append(sample)
        } catch let error as CaptureTimelineError {
            switch error {
            case .invalidTimestamp(_),
                 .invalidMediaTime,
                 .nonMonotonicSample(_, _, _),
                 .sampleOutsideRecordingSegment(_):
                await writer.recordRejectedSample(stream: sample.stream)
            default:
                failCapture("media-processing-failure")
            }
        } catch {
            failCapture("media-processing-failure")
        }
    }

    func consumeCursor(_ sample: RecorderCursorSample) async {
        await acquireSampleGate()
        defer { releaseSampleGate() }
        guard state == .recording, let cursorWriter, let activeWorkspace else { return }
        do {
            let mapped = try await timeline.map(sample.timestamp, stream: .cursorEvents)
            let event = CursorEvent(
                id: StableUUID.derived(
                    from: projectID,
                    discriminator: "cursor:\(mapped.projectNanoseconds):\(sample.type.rawValue):\(sample.normalizedX):\(sample.normalizedY)"
                ),
                timeMs: mapped.projectMilliseconds,
                type: sample.type,
                normalizedX: sample.normalizedX,
                normalizedY: sample.normalizedY,
                deltaX: sample.deltaX,
                deltaY: sample.deltaY,
                sourceReferenceID: "\(activeWorkspace.timelineSegmentID.uuidString.lowercased()):\(CaptureArtifactRole.screenVideo.rawValue)",
                sourceTimeMs: mapped.sourceOffsetMilliseconds
            )
            try await cursorWriter.append(event)
        } catch CaptureTimelineError.sampleOutsideRecordingSegment(_) {
            // A pointer sample from just before a segment handover.
            return
        } catch {
            failCapture("cursor-processing-failure")
        }
    }

    /// Interruption drains the sample queues, so a sample handler must not
    /// await it from inside its own delivery.
    private func failCapture(_ code: String) {
        Task { await self.interrupt(failureCode: code) }
    }

    func segmentBoundary(requestedAt: CMTime) async throws -> CaptureMonotonicTimestamp {
        let writerTime = await writer?.metrics().lastTimestamp
        let candidate = writerTime.map { max($0, requestedAt) } ?? requestedAt
        segmentEndTime = candidate
        return try CaptureMonotonicTimestamp(candidate)
    }

}
