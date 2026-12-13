import ApplicationServices
import CoreGraphics
import Foundation

struct WindowTabGroupRevealRequest: @unchecked Sendable {
    struct Entry: @unchecked Sendable {
        let memberID: String
        let window: AXUIElement
        let originalFrame: CGRect
        let targetFrame: CGRect?
        let wasMinimized: Bool
    }

    let entries: [Entry]
    let geometries: [WindowDragSnapScreenGeometry]
}

struct WindowTabGroupRevealResult: Sendable {
    let framesByMemberID: [String: CGRect]
    fileprivate let request: WindowTabGroupRevealRequest
    let cancellation: WindowTabGroupAXTransactionCancellation

    var isCancelled: Bool { cancellation.isCancelled }
}

/// Restores detached members without running foreign-process waits on the main
/// actor. The service owns identity and Space bookkeeping; this worker owns the
/// reversible AX visibility/geometry transaction only.
final class WindowTabGroupVisibilityExecutor: @unchecked Sendable {
    private let queue = DispatchQueue(
        label: "de.vossmedien.DisplayPilot.window-tab-visibility",
        qos: .userInitiated
    )

    func reveal(
        _ request: WindowTabGroupRevealRequest,
        cancellation: WindowTabGroupAXTransactionCancellation
    ) async throws -> WindowTabGroupRevealResult {
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                queue.async {
                    do {
                        continuation.resume(returning: try Self.perform(
                            request,
                            cancellation: cancellation
                        ))
                    } catch {
                        continuation.resume(throwing: error)
                    }
                }
            }
        } onCancel: {
            cancellation.cancel()
        }
    }

    func rollback(_ result: WindowTabGroupRevealResult) async {
        await withCheckedContinuation { continuation in
            queue.async {
                Self.rollback(
                    result.request.entries,
                    geometries: result.request.geometries
                )
                continuation.resume()
            }
        }
    }

    private static func perform(
        _ request: WindowTabGroupRevealRequest,
        cancellation: WindowTabGroupAXTransactionCancellation
    ) throws -> WindowTabGroupRevealResult {
        try cancellation.checkCancellation()
        guard !request.geometries.isEmpty else {
            throw WindowTabGroupWindowError.geometryRejected
        }
        var changed: [WindowTabGroupRevealRequest.Entry] = []
        var framesByMemberID: [String: CGRect] = [:]

        do {
            for entry in request.entries {
                try cancellation.checkCancellation()
                WindowTabGroupAXTransactionSupport.configure(entry.window)
                changed.append(entry)
                guard WindowTabGroupAXTransactionSupport.setMinimized(
                    false,
                    window: entry.window,
                    cancellation: cancellation
                ) else { throw WindowTabGroupWindowError.visibilityRejected }

                let frame: CGRect
                if let targetFrame = entry.targetFrame {
                    guard let applied = WindowTabGroupAXTransactionSupport.applyFrame(
                        targetFrame,
                        to: entry.window,
                        referenceFrame: targetFrame,
                        geometries: request.geometries,
                        cancellation: cancellation
                    ) else { throw WindowTabGroupWindowError.geometryRejected }
                    frame = applied
                } else {
                    frame = entry.originalFrame
                }
                try cancellation.checkCancellation()
                _ = AXUIElementPerformAction(
                    entry.window,
                    kAXRaiseAction as CFString
                )
                framesByMemberID[entry.memberID] = frame
                try cancellation.checkCancellation()
            }
            try cancellation.checkCancellation()
            return WindowTabGroupRevealResult(
                framesByMemberID: framesByMemberID,
                request: request,
                cancellation: cancellation
            )
        } catch {
            rollback(changed, geometries: request.geometries)
            throw error
        }
    }

    private static func rollback(
        _ entries: [WindowTabGroupRevealRequest.Entry],
        geometries: [WindowDragSnapScreenGeometry]
    ) {
        for entry in entries.reversed() {
            _ = WindowTabGroupAXTransactionSupport.applyFrame(
                entry.originalFrame,
                to: entry.window,
                referenceFrame: entry.originalFrame,
                geometries: geometries
            )
            _ = WindowTabGroupAXTransactionSupport.setMinimized(
                entry.wasMinimized,
                window: entry.window
            )
        }
    }
}
