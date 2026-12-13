import ApplicationServices
import CoreGraphics
import Foundation

struct WindowTabGroupTransitionRequest: @unchecked Sendable {
    struct Entry: @unchecked Sendable {
        let memberID: String
        let window: AXUIElement
        let referenceFrame: CGRect
        let targetFrame: CGRect
        let destinationGeometry: WindowDragSnapScreenGeometry
        let isSelected: Bool
        let wasMinimized: Bool
    }

    let entries: [Entry]
    let geometries: [WindowDragSnapScreenGeometry]
    let displayFrames: [CGRect]
}

struct WindowTabGroupTransitionResult: Sendable {
    let framesByMemberID: [String: CGRect]
    fileprivate let request: WindowTabGroupTransitionRequest
    let cancellation: WindowTabGroupAXTransactionCancellation

    var isCancelled: Bool { cancellation.isCancelled }
}

/// Runs a whole stack reconciliation on one serial worker. Accessibility calls
/// into Chromium and other foreign processes can block for their configured
/// messaging timeout; none of those waits may occupy DisplayPilot's main actor.
final class WindowTabGroupTransitionExecutor: @unchecked Sendable {
    private let queue = DispatchQueue(
        label: "de.vossmedien.DisplayPilot.window-tab-transition",
        qos: .userInitiated
    )

    func execute(
        _ request: WindowTabGroupTransitionRequest,
        cancellation: WindowTabGroupAXTransactionCancellation
    ) async throws -> WindowTabGroupTransitionResult {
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

    func rollback(_ result: WindowTabGroupTransitionResult) async {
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
        _ request: WindowTabGroupTransitionRequest,
        cancellation: WindowTabGroupAXTransactionCancellation
    ) throws -> WindowTabGroupTransitionResult {
        try cancellation.checkCancellation()
        guard !request.geometries.isEmpty,
              request.entries.filter(\.isSelected).count == 1
        else { throw WindowTabGroupWindowError.geometryRejected }

        let entries = request.entries.sorted { first, second in
            first.isSelected && !second.isSelected
        }
        var changedEntries: [WindowTabGroupTransitionRequest.Entry] = []
        var framesByMemberID: [String: CGRect] = [:]

        do {
            for entry in entries {
                try cancellation.checkCancellation()
                WindowTabGroupAXTransactionSupport.configure(entry.window)
                changedEntries.append(entry)

                if entry.isSelected {
                    guard WindowTabGroupAXTransactionSupport.setMinimized(
                        false,
                        window: entry.window,
                        cancellation: cancellation
                    ), let frame = WindowTabGroupAXTransactionSupport.applyFrame(
                        entry.targetFrame,
                        to: entry.window,
                        referenceFrame: entry.targetFrame,
                        geometries: request.geometries,
                        cancellation: cancellation
                    ) else {
                        throw WindowTabGroupWindowError.geometryRejected
                    }
                    try cancellation.checkCancellation()
                    _ = AXUIElementPerformAction(
                        entry.window,
                        kAXRaiseAction as CFString
                    )
                    framesByMemberID[entry.memberID] = frame
                    try cancellation.checkCancellation()
                    continue
                }

                // Pre-position a minimized member before restoring it. Apps
                // which accept that AX write never flash at the old desktop
                // position; a second parking readback handles apps which defer
                // geometry until the window is restored.
                if WindowTabGroupAXTransactionSupport.minimizedState(
                    of: entry.window
                ) == true {
                    _ = WindowTabGroupAXTransactionSupport.park(
                        entry.window,
                        at: entry.targetFrame,
                        destinationGeometry: entry.destinationGeometry,
                        displayFrames: request.displayFrames,
                        cancellation: cancellation
                    )
                }
                guard WindowTabGroupAXTransactionSupport.setMinimized(
                    false,
                    window: entry.window,
                    cancellation: cancellation
                ), let frame = WindowTabGroupAXTransactionSupport.park(
                    entry.window,
                    at: entry.targetFrame,
                    destinationGeometry: entry.destinationGeometry,
                    displayFrames: request.displayFrames,
                    cancellation: cancellation
                ) else {
                    throw WindowTabGroupWindowError.visibilityRejected
                }
                framesByMemberID[entry.memberID] = frame
                try cancellation.checkCancellation()
            }

            try cancellation.checkCancellation()
            return WindowTabGroupTransitionResult(
                framesByMemberID: framesByMemberID,
                request: request,
                cancellation: cancellation
            )
        } catch {
            rollback(changedEntries, geometries: request.geometries)
            throw error
        }
    }

    private static func rollback(
        _ entries: [WindowTabGroupTransitionRequest.Entry],
        geometries: [WindowDragSnapScreenGeometry]
    ) {
        for entry in entries.reversed() {
            _ = WindowTabGroupAXTransactionSupport.applyFrame(
                entry.referenceFrame,
                to: entry.window,
                referenceFrame: entry.referenceFrame,
                geometries: geometries
            )
            _ = WindowTabGroupAXTransactionSupport.setMinimized(
                entry.wasMinimized,
                window: entry.window
            )
        }
    }
}
