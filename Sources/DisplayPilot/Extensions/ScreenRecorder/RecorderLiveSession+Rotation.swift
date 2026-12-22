import CoreMedia
import Foundation
import RecorderCapture
import RecorderCore

/// The segment that was handed over but still accepts late samples.
struct RecorderRetiringSegment: Sendable {
    var writer: RecorderSegmentMediaWriter
    var cursorWriter: RecorderCursorEventWriter?
    var workspace: CaptureSegmentWorkspace
    var boundary: CMTime
    var projectRange: MillisecondRange
}

extension RecorderLiveSession {
    func rotateSegmentForRecoveryCheckpoint() async {
        guard state == .recording else { return }
        do {
            try await handOverToNextSegment()
            guard state == .recording else { return }
            try await saveProject(isIncomplete: true, failureCode: nil)
            guard state == .recording else { return }
            scheduleSegmentRotation()
        } catch {
            await interrupt(failureCode: "segment-rotation-failure")
        }
    }

    /// Screen, camera and audio keep running; only the writers change. Once the
    /// next recovery segment exists this runs to completion, because an unused
    /// segment would block a clean stop.
    private func handOverToNextSegment() async throws {
        let workspace = try await recovery.beginSegment(
            index: nextSegmentIndex,
            timelineSegmentID: UUID(),
            now: Date()
        )
        nextSegmentIndex += 1
        let nextWriter = try makeSegmentWriter(workspace)
        try await nextWriter.prepare()
        let nextCursorWriter = try makeCursorWriter(workspace)
        do {
            try await swapWriters(to: nextWriter, cursorWriter: nextCursorWriter, workspace: workspace)
        } catch {
            await nextWriter.cancel()
            await nextCursorWriter?.cancel()
            throw error
        }
        let retirement = Task {
            // Audio and camera queues deliver a little behind the screen.
            try? await Task.sleep(for: .milliseconds(400))
            try await self.finalizeRetiringSegment()
        }
        retirementTask = retirement
        try await retirement.value
    }

    private func swapWriters(
        to nextWriter: RecorderSegmentMediaWriter,
        cursorWriter nextCursorWriter: RecorderCursorEventWriter?,
        workspace: CaptureSegmentWorkspace
    ) async throws {
        await acquireSampleGate()
        defer { releaseSampleGate() }
        guard state == .recording,
              let oldWriter = writer,
              let oldWorkspace = activeWorkspace,
              let frame = await oldWriter.lastScreenFrame()
        else { throw RecorderLiveSessionError.invalidState }
        let now = CMClockGetTime(CMClockGetHostTimeClock())
        let afterLastFrame = frame.presentationTimestamp + CMTime(value: 1, timescale: 1_000)
        let rolled = try await timeline.rollover(
            to: workspace.timelineSegmentID,
            at: CaptureMonotonicTimestamp(max(now, afterLastFrame))
        )
        guard let projectRange = rolled.closed.projectRange else {
            throw RecorderLiveSessionError.projectCouldNotBeFinalized
        }
        let boundary = CMTime(value: rolled.opened.sourceStartNanoseconds, timescale: 1_000_000_000)
        let openingFrame = try CaptureClockNormalizer.alignPresentationTime(frame.sampleBuffer, to: boundary)
        try await nextWriter.append(CaptureMediaSample(stream: .screen, sampleBuffer: openingFrame))
        retiringSegment = RecorderRetiringSegment(
            writer: oldWriter,
            cursorWriter: cursorWriter,
            workspace: oldWorkspace,
            boundary: boundary,
            projectRange: projectRange
        )
        writer = nextWriter
        cursorWriter = nextCursorWriter
        activeWorkspace = workspace
    }

    private func finalizeRetiringSegment() async throws {
        await acquireSampleGate()
        let retiring = retiringSegment
        retiringSegment = nil
        releaseSampleGate()
        guard let retiring else { return }
        var roles = try await retiring.writer.finish(endingAt: retiring.boundary)
        if try await retiring.cursorWriter?.finish() == true {
            roles.insert(.cursorEvents)
        }
        try await recovery.finalizeSegment(
            id: retiring.workspace.segmentID,
            roles: roles,
            projectStartMs: retiring.projectRange.startMs,
            durationMs: retiring.projectRange.durationMs,
            now: Date()
        )
        let metrics = await retiring.writer.metrics()
        finalizedBytes += metrics.writtenBytes
        writerDroppedScreenFrames += metrics.droppedScreenFrames
        writerDroppedNonScreenSamples += metrics.droppedNonScreenSamples
    }

    func acquireSampleGate() async {
        if !sampleGateIsActive {
            sampleGateIsActive = true
            return
        }
        await withCheckedContinuation { sampleGateWaiters.append($0) }
    }

    func releaseSampleGate() {
        guard !sampleGateWaiters.isEmpty else {
            sampleGateIsActive = false
            return
        }
        sampleGateWaiters.removeFirst().resume()
    }
}
