@preconcurrency import AVFoundation
@preconcurrency import ScreenCaptureKit
import AppKit
import CoreMedia
import Foundation
import RecorderCapture
import RecorderCore
import VideoToolbox

extension RecorderLiveSession {
    func stop() async throws -> RecorderLiveSessionResult {
        await acquireLifecycleOperation()
        defer { releaseLifecycleOperation() }
        if state == .stopped {
            return RecorderLiveSessionResult(projectID: projectID, bundleURL: bundleURL)
        }
        guard state == .recording || state == .paused else {
            throw RecorderLiveSessionError.invalidState
        }
        let stoppedFromRecording = state == .recording
        await quiesceSegmentRotation()
        guard state == (stoppedFromRecording ? .recording : .paused) else {
            throw RecorderLiveSessionError.invalidState
        }
        if stoppedFromRecording {
            try await stopCaptureSources()
            guard state == .recording else { throw RecorderLiveSessionError.invalidState }
            let boundary = try await segmentBoundary()
            guard state == .recording else { throw RecorderLiveSessionError.invalidState }
            _ = try await timeline.stop(at: boundary)
            guard state == .recording else { throw RecorderLiveSessionError.invalidState }
            try await finalizeCurrentSegment()
            guard state == .recording else { throw RecorderLiveSessionError.invalidState }
        }
        try await recovery.markStopped(now: Date())
        guard state == (stoppedFromRecording ? .recording : .paused) else {
            throw RecorderLiveSessionError.invalidState
        }
        try await saveProject(isIncomplete: false, failureCode: nil)
        guard state == (stoppedFromRecording ? .recording : .paused) else {
            throw RecorderLiveSessionError.invalidState
        }
        finishReceiver()
        state = .stopped
        return RecorderLiveSessionResult(projectID: projectID, bundleURL: bundleURL)
    }

    @discardableResult
    func cancel() async -> RecorderLiveSessionCancellationOutcome {
        if let interruptionTask {
            // An automatic capture failure already owns finalization and
            // recovery promotion. A late Cancel click must not delete the
            // partial project while that transaction is still running.
            let code = await interruptionTask.value
            if await hasRecoverableScreenMedia() {
                return .recoveryPreserved(code: code)
            }
            state = .cancelled
            await discardCancelledArtifacts()
            return .discarded
        }
        if state == .interrupted {
            if await hasRecoverableScreenMedia() {
                return .recoveryPreserved(
                    code: interruptionReason ?? "recovery-persist-failure"
                )
            }
            state = .cancelled
            await discardCancelledArtifacts()
            return .discarded
        }
        if state == .stopped { return .alreadyFinished }
        if state == .cancelled { return .discarded }
        state = .cancelled
        await quiesceSegmentRotation()
        try? await stopCaptureSources()
        await discardCancelledArtifacts()
        finishReceiver()
        return .discarded
    }

    @discardableResult
    func interrupt(reason _: String) async -> String {
        await interrupt(failureCode: "capture-interrupted")
    }

    @discardableResult
    func interrupt(failureCode: String) async -> String {
        if let interruptionTask { return await interruptionTask.value }
        if state == .interrupted {
            return interruptionReason ?? "recovery-persist-failure"
        }
        guard state != .stopped, state != .cancelled else {
            return interruptionReason ?? failureCode
        }
        state = .interrupted
        interruptionReason = nil
        segmentRotationTask?.cancel()
        segmentRotationTask = nil
        let task = Task { await self.performInterruption(failureCode: failureCode) }
        interruptionTask = task
        let publishedCode = await task.value
        interruptionTask = nil
        return publishedCode
    }

    private func performInterruption(failureCode: String) async -> String {
        try? await stopCaptureSources()

        if writer != nil {
            if let boundary = try? await segmentBoundary() {
                let timelineState = await timeline.currentState()
                if timelineState == .recording {
                    _ = try? await timeline.pause(at: boundary)
                }
            }
            do {
                try await finalizeCurrentSegment()
            } catch {
                await writer?.cancel()
                await cursorWriter?.cancel()
                writer = nil
                cursorWriter = nil
                activeWorkspace = nil
            }
        }
        var persistenceFailed = false
        do {
            try await recovery.markInterrupted(code: failureCode, now: Date())
        } catch {
            persistenceFailed = true
        }
        do {
            try await saveProject(isIncomplete: true, failureCode: failureCode)
        } catch {
            persistenceFailed = true
        }
        let publishedCode = persistenceFailed
            ? "recovery-persist-failure"
            : failureCode
        interruptionReason = publishedCode
        finishReceiver()
        return publishedCode
    }

    func discardCancelledArtifacts() async {
        if let finalization = segmentFinalizationTask {
            finalization.cancel()
            _ = await finalization.result
            segmentFinalizationTask = nil
        }
        let writerToCancel = writer
        let cursorWriterToCancel = cursorWriter
        writer = nil
        cursorWriter = nil
        activeWorkspace = nil
        await writerToCancel?.cancel()
        await cursorWriterToCancel?.cancel()
        try? fileManager.removeItem(at: bundleURL)
    }

    func metrics() async -> RecorderLiveMetrics {
        if let available = try? bundleURL.resourceValues(
            forKeys: [.volumeAvailableCapacityForImportantUsageKey]
        ).volumeAvailableCapacityForImportantUsage {
            latestAvailableBytes = available
            let observation = await storageGuard.observe(
                availableCapacityBytes: available
            )
            if observation.shouldInterruptAndPreserveRecovery {
                await interrupt(failureCode: "low-disk-space")
            }
        }
        let current = await writer?.metrics()
        let performance = capturePerformance(currentWriterMetrics: current)
        return RecorderLiveMetrics(
            elapsedMs: latestProjectMilliseconds,
            systemAudioLevel: current?.systemAudioLevel ?? 0,
            microphoneLevel: current?.microphoneLevel ?? 0,
            writtenBytes: finalizedBytes + (current?.writtenBytes ?? 0),
            availableBytes: latestAvailableBytes,
            observedScreenFrames: performance.observedScreenFrames,
            droppedFrames: performance.droppedScreenFrames,
            droppedNonScreenSamples: performance.droppedNonScreenSamples,
            interruptionCode: interruptionReason
        )
    }

    func configureOutputs() async throws {
        let receiver = RecorderStreamOutput(
            onSample: { [weak self] sample in
                await self?.consume(sample)
            },
            onFailure: { [weak self] in
                await self?.interrupt(failureCode: "capture-stream-failure")
            }
        )
        self.receiver = receiver
        if let cameraDeviceID = validatedConfiguration.encoding.cameraDeviceID {
            cameraCapture = try RecorderCameraCapture(
                deviceID: cameraDeviceID,
                receiver: receiver
            )
        }
        if validatedConfiguration.encoding.cursorCapture == .metadata {
            let rect = captureRectForCursorEvents()
            cursorMonitor = await MainActor.run {
                RecorderCursorEventMonitor(captureRect: rect) { [weak self] sample in
                    await self?.consumeCursor(sample)
                }
            }
        }
    }

    func beginPendingSegment(timelineSegmentID: UUID) async throws {
        let workspace = try await recovery.beginSegment(
            index: nextSegmentIndex,
            timelineSegmentID: timelineSegmentID,
            now: Date()
        )
        nextSegmentIndex += 1
        var streams: Set<CaptureStreamKind> = [.screen]
        if configuration.capturesSystemAudio { streams.insert(.systemAudio) }
        if validatedConfiguration.encoding.microphoneDeviceID != nil { streams.insert(.microphone) }
        if cameraCapture != nil { streams.insert(.camera) }
        writer = try RecorderSegmentMediaWriter(
            workspace: workspace,
            encoding: validatedConfiguration.encoding,
            streams: streams,
            cameraDimensions: cameraCapture?.dimensions
        )
        if validatedConfiguration.encoding.cursorCapture == .metadata {
            cursorWriter = try RecorderCursorEventWriter(
                workspace: workspace
            )
        }
        activeWorkspace = workspace
    }

    func finalizeCurrentSegment() async throws {
        if let segmentFinalizationTask {
            try await segmentFinalizationTask.value
            return
        }
        let task = Task { try await self.performFinalizeCurrentSegment() }
        segmentFinalizationTask = task
        do {
            try await task.value
            segmentFinalizationTask = nil
        } catch {
            segmentFinalizationTask = nil
            throw error
        }
    }

    private func performFinalizeCurrentSegment() async throws {
        guard let writer, let workspace = activeWorkspace else {
            throw RecorderLiveSessionError.invalidState
        }
        var roles = try await writer.finish()
        let metrics = await writer.metrics()
        if try await cursorWriter?.finish() == true {
            roles.insert(.cursorEvents)
        }
        guard roles.contains(.screenVideo) else {
            throw RecorderLiveSessionError.projectCouldNotBeFinalized
        }
        let durationMs = try await finalizedScreenDurationMs(in: workspace)
        let timelineSegment = try await timeline.commitFinalizedDuration(
            segmentID: workspace.timelineSegmentID,
            durationMs: durationMs
        )
        guard let projectRange = timelineSegment.projectRange else {
            throw RecorderLiveSessionError.projectCouldNotBeFinalized
        }
        // Live mapping briefly includes ScreenCaptureKit start/stop latency.
        // Once the screen asset is finalized, expose the corrected media end
        // in the HUD instead of retaining that larger provisional maximum.
        latestProjectMilliseconds = projectRange.endMs
        try await recovery.finalizeSegment(
            id: workspace.segmentID,
            roles: roles,
            projectStartMs: projectRange.startMs,
            durationMs: projectRange.durationMs,
            now: Date()
        )
        finalizedBytes += metrics.writtenBytes
        writerDroppedScreenFrames += metrics.droppedScreenFrames
        writerDroppedNonScreenSamples += metrics.droppedNonScreenSamples
        self.writer = nil
        cursorWriter = nil
        activeWorkspace = nil
    }

    private func finalizedScreenDurationMs(
        in workspace: CaptureSegmentWorkspace
    ) async throws -> Int64 {
        let duration = try await AVURLAsset(
            url: workspace.artifactURL(for: .screenVideo)
        ).load(.duration)
        guard duration.isValid, duration.isNumeric, !duration.isIndefinite, duration > .zero else {
            throw RecorderLiveSessionError.projectCouldNotBeFinalized
        }
        let milliseconds = CMTimeConvertScale(
            duration,
            timescale: 1_000,
            method: .roundHalfAwayFromZero
        ).value
        guard milliseconds > 0 else {
            throw RecorderLiveSessionError.projectCouldNotBeFinalized
        }
        return milliseconds
    }

}
