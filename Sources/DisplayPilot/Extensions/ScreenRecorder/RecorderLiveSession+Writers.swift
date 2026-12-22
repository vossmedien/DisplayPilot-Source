import AVFoundation
import CoreMedia
import Foundation
import RecorderCapture

extension RecorderLiveSession {
    func makeSegmentWriter(_ workspace: CaptureSegmentWorkspace) throws -> RecorderSegmentMediaWriter {
        var streams: Set<CaptureStreamKind> = [.screen]
        if configuration.capturesSystemAudio { streams.insert(.systemAudio) }
        if validatedConfiguration.encoding.microphoneDeviceID != nil { streams.insert(.microphone) }
        if cameraCapture != nil { streams.insert(.camera) }
        return try RecorderSegmentMediaWriter(
            workspace: workspace,
            encoding: validatedConfiguration.encoding,
            streams: streams,
            cameraDimensions: cameraCapture?.dimensions
        )
    }

    func makeCursorWriter(_ workspace: CaptureSegmentWorkspace) throws -> RecorderCursorEventWriter? {
        guard validatedConfiguration.encoding.cursorCapture == .metadata else { return nil }
        return try RecorderCursorEventWriter(workspace: workspace)
    }

    func noteMicrophoneDisconnected() {
        microphoneDisconnected = true
    }

    func finalizedScreenDurationMs(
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

    func hasRecoverableScreenMedia() async -> Bool {
        if await writer?.metrics().firstTimestamp != nil { return true }
        guard let manifest = try? await recovery.snapshot() else { return false }
        return manifest.segments.contains { segment in
            segment.state == .finalized
                && segment.artifacts.contains { $0.role == .screenVideo }
        }
    }
}
