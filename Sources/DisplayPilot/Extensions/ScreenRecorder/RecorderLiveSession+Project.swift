@preconcurrency import AVFoundation
@preconcurrency import ScreenCaptureKit
import AppKit
import CoreMedia
import Foundation
import RecorderCapture
import RecorderCore
import VideoToolbox

extension RecorderLiveSession {
    func saveProject(isIncomplete: Bool, failureCode: String?) async throws {
        let captureManifest = try await recovery.snapshot()
        let timelineSegments = await timeline.snapshot()
        let timelineByID = Dictionary(uniqueKeysWithValues: timelineSegments.map { ($0.id, $0) })
        var media: [RecorderMediaReference] = []
        var clipsByRole: [CaptureArtifactRole: [TimelineClip]] = [:]

        for segment in captureManifest.segments where segment.state == .finalized {
            guard let projectStartMs = segment.projectStartMs,
                  let durationMs = segment.durationMs
            else { throw RecorderLiveSessionError.projectCouldNotBeFinalized }
            let (projectEndMs, overflow) = projectStartMs.addingReportingOverflow(durationMs)
            guard !overflow,
                  let range = try? MillisecondRange(startMs: projectStartMs, endMs: projectEndMs),
                  timelineByID[segment.timelineSegmentID]?.projectRange == range
            else { throw RecorderLiveSessionError.projectCouldNotBeFinalized }
            for artifact in segment.artifacts {
                let referenceID = "\(segment.timelineSegmentID.uuidString.lowercased()):\(artifact.role.rawValue)"
                let relativePath = "media/\(artifact.relativePath)"
                media.append(RecorderMediaReference(
                    relativePath: relativePath,
                    mediaType: Self.mediaType(for: artifact.role),
                    sourceReferenceID: referenceID,
                    durationMs: range.durationMs,
                    byteCount: artifact.byteCount
                ))
                let sourceRange = try MillisecondRange(startMs: 0, endMs: range.durationMs)
                clipsByRole[artifact.role, default: []].append(TimelineClip(
                    sourceReferenceID: referenceID,
                    sourceRange: sourceRange,
                    projectStartMs: range.startMs,
                    linkedGroupID: segment.timelineSegmentID
                ))
            }
        }

        let tracks = CaptureArtifactRole.allCases.compactMap { role -> TimelineTrack? in
            guard let clips = clipsByRole[role], !clips.isEmpty else { return nil }
            return TimelineTrack(
                type: Self.trackType(for: role),
                name: Self.trackName(for: role),
                clips: clips.sorted { $0.projectStartMs < $1.projectStartMs }
            )
        }
        let oldDocument = try await projectStore.load(from: bundleURL)
        let now = Date()
        let latestCommitted = captureManifest.segments
            .filter { $0.state == .finalized }
            .map(\.index)
            .max() ?? -1
        var document = oldDocument
        document.manifest.modifiedAt = now
        document.manifest.media = media.sorted { $0.relativePath < $1.relativePath }
        document.manifest.timeline = RecorderTimeline(tracks: tracks)
        document.manifest.capturePerformance = capturePerformance(currentWriterMetrics: await writer?.metrics())
        document.cursorEvents = try loadCursorEvents(from: captureManifest)
        RecorderPresentationService.apply(presentationPreset, to: &document)
        document.recovery = RecorderRecoveryState(
            autosaveSequence: oldDocument.recovery.autosaveSequence + 1,
            lastCommittedSegment: latestCommitted,
            isIncompleteCapture: isIncomplete,
            lastCheckpointAt: now,
            failureCode: failureCode
        )
        try await projectStore.save(document, to: bundleURL)
    }

    func capturePerformance(
        currentWriterMetrics: RecorderSegmentWriterMetrics?
    ) -> RecorderCapturePerformance {
        let activeReceiverMetrics = receiver?.metrics() ?? RecorderStreamOutputMetrics()
        return RecorderCapturePerformance(
            observedScreenFrames: finalizedReceiverMetrics.observedScreenFrames
                + activeReceiverMetrics.observedScreenFrames,
            droppedScreenFrames: writerDroppedScreenFrames
                + (currentWriterMetrics?.droppedScreenFrames ?? 0)
                + finalizedReceiverMetrics.droppedScreenFrames
                + activeReceiverMetrics.droppedScreenFrames,
            droppedNonScreenSamples: writerDroppedNonScreenSamples
                + (currentWriterMetrics?.droppedNonScreenSamples ?? 0)
                + finalizedReceiverMetrics.droppedNonScreenSamples
                + activeReceiverMetrics.droppedNonScreenSamples
        )
    }

    func finishReceiver() {
        guard let receiver else { return }
        finalizedReceiverMetrics = receiver.metrics()
        receiver.finish()
        self.receiver = nil
    }

    func loadCursorEvents(from manifest: CaptureRecoveryManifest) throws -> [CursorEvent] {
        let decoder = JSONDecoder()
        var events: [CursorEvent] = []
        for segment in manifest.segments where segment.state == .finalized {
            guard let artifact = segment.artifacts.first(where: { $0.role == .cursorEvents }) else { continue }
            let url = bundleURL.appendingPathComponent("media/\(artifact.relativePath)")
            let data = try Data(contentsOf: url, options: .mappedIfSafe)
            for line in data.split(separator: 0x0A) where !line.isEmpty {
                events.append(try decoder.decode(CursorEvent.self, from: Data(line)))
            }
        }
        return events.sorted { ($0.timeMs, $0.id.uuidString) < ($1.timeMs, $1.id.uuidString) }
    }

    func scheduleSegmentRotation() {
        segmentRotationTask?.cancel()
        segmentRotationTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(60))
            guard !Task.isCancelled else { return }
            await self?.rotateSegmentForRecoveryCheckpoint()
        }
    }

    func quiesceSegmentRotation() async {
        if let rotation = segmentRotationTask {
            rotation.cancel()
            await rotation.value
        }
        // A rotation already past its sleep may have scheduled the next timer
        // before the waiting user action resumed on this actor.
        segmentRotationTask?.cancel()
        segmentRotationTask = nil
    }

    func rotateSegmentForRecoveryCheckpoint() async {
        guard state == .recording else { return }
        do {
            try await stopCaptureSources()
            guard state == .recording else { return }
            let boundary = try await segmentBoundary()
            guard state == .recording else { return }
            _ = try await timeline.pause(at: boundary)
            guard state == .recording else { return }
            try await finalizeCurrentSegment()
            guard state == .recording else { return }
            try await recovery.markPaused(now: Date())
            guard state == .recording else { return }
            try await saveProject(isIncomplete: true, failureCode: nil)
            guard state == .recording else { return }
            try await recovery.markRecording(now: Date())
            guard state == .recording else { return }
            try await beginPendingSegment(timelineSegmentID: UUID())
            guard state == .recording else { return }
            try await startCaptureSources()
            guard state == .recording else { return }
            scheduleSegmentRotation()
        } catch {
            await interrupt(failureCode: "segment-rotation-failure")
        }
    }

    func captureRectForCursorEvents() -> CGRect {
        switch source.mode {
        case .window:
            return contentFilter.includedWindows.first?.frame ?? contentFilter.contentRect
        case .display:
            if let displayID = source.displayID { return CGDisplayBounds(displayID) }
            return contentFilter.contentRect
        case .region:
            guard let displayID = source.displayID, let region = source.region else {
                return contentFilter.contentRect
            }
            let bounds = CGDisplayBounds(displayID)
            let display = contentFilter.includedDisplays.first
            let scaleX = max(CGFloat(display?.width ?? Int(bounds.width)) / max(bounds.width, 1), 1)
            let scaleY = max(CGFloat(display?.height ?? Int(bounds.height)) / max(bounds.height, 1), 1)
            return CGRect(
                x: bounds.minX + CGFloat(region.x) / scaleX,
                y: bounds.minY + CGFloat(region.y) / scaleY,
                width: CGFloat(region.width) / scaleX,
                height: CGFloat(region.height) / scaleY
            )
        }
    }

}
