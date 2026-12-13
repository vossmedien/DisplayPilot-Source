import AppKit
import Foundation
import ScreenCaptureKit

extension WindowSwitcherPreviewCaptureService {
    nonisolated static func append(
        _ result: PreviewCaptureResult,
        to batch: inout WindowSwitcherPreviewBatch
    ) {
        if let image = result.image {
            batch.recordCaptured(image, itemID: result.itemID)
        } else if let fallbackReason = result.fallbackReason {
            batch.unavailable[result.itemID] = fallbackReason
        }
    }

    nonisolated static func serviceError(
        for resolution: WindowSwitcherPreviewWindowResolver.Resolution
    ) -> WindowSwitcherServiceError {
        switch fallbackReason(for: resolution) {
        case .identityChanged:
            .windowIdentityChanged
        case .captureUnsupported:
            .captureUnsupported
        default:
            .missingWindowReference
        }
    }

    nonisolated static func fallbackReason(
        for resolution: WindowSwitcherPreviewWindowResolver.Resolution
    ) -> WindowSwitcherPreviewFallbackReason {
        switch resolution {
        case .matched:
            .captureFailedRetryable
        case .unavailable(let reason):
            reason
        }
    }

    nonisolated static func fallbackReason(for error: Error) -> WindowSwitcherPreviewFallbackReason {
        switch error as? WindowSwitcherServiceError {
        case .screenRecordingPermissionRequired:
            .permissionMissing
        case .missingWindowReference:
            .windowReferenceMissing
        case .windowIdentityChanged:
            .identityChanged
        case .captureUnsupported:
            .captureUnsupported
        default:
            .captureFailedRetryable
        }
    }

    nonisolated static func previewImage(from image: CGImage) -> NSImage {
        let cropped = WindowSwitcherPreviewImageProcessor
            .croppingTransparentMargins(from: image)
        let size = NSSize(width: cropped.width, height: cropped.height)
        return NSImage(cgImage: cropped, size: size)
    }

    nonisolated static func flushIfNeeded(
        _ batch: inout WindowSwitcherPreviewBatch,
        lastFlush: inout ContinuousClock.Instant,
        continuation: AsyncStream<WindowSwitcherPreviewBatch>.Continuation,
        force: Bool
    ) {
        guard !batch.captured.isEmpty || !batch.unavailable.isEmpty else {
            return
        }

        let elapsed = lastFlush.duration(to: .now)
        if force ||
            batch.captured.count + batch.unavailable.count >= 4 ||
            elapsed >= .milliseconds(80) {
            continuation.yield(batch)
            batch = WindowSwitcherPreviewBatch()
            lastFlush = .now
        }
    }
}

struct PreviewCaptureCandidate: @unchecked Sendable {
    let request: WindowSwitcherPreviewRequest
    let window: SCWindow
}

struct PreviewCaptureResult: @unchecked Sendable {
    let itemID: String
    let image: NSImage?
    let fallbackReason: WindowSwitcherPreviewFallbackReason?
}

struct IndexedPreviewCaptureResult: @unchecked Sendable {
    let index: Int
    let result: PreviewCaptureResult
}
