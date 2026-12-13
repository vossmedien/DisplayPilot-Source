import ApplicationServices
import CoreGraphics
import Foundation

struct WindowTabGroupSelectionTransactionRequest: @unchecked Sendable {
    let selectedWindow: AXUIElement
    let selectedReferenceFrame: CGRect
    let selectedWasMinimized: Bool
    let outgoingWindow: AXUIElement?
    let outgoingReferenceFrame: CGRect?
    let outgoingWasMinimized: Bool?
    let desiredFrame: CGRect
    let outgoingHideoutFrame: CGRect?
    let destinationGeometry: WindowDragSnapScreenGeometry
    let geometries: [WindowDragSnapScreenGeometry]
    let displayFrames: [CGRect]
}

struct WindowTabGroupSelectionTransactionResult: Sendable {
    let selectedFrame: CGRect
    let outgoingFrame: CGRect?
    fileprivate let request: WindowTabGroupSelectionTransactionRequest
    let cancellation: WindowTabGroupAXTransactionCancellation

    var isCancelled: Bool { cancellation.isCancelled }
}

/// Serializes the blocking Accessibility part of a tab switch away from the
/// main actor. A selection changes exactly two foreign windows: the incoming
/// member takes the shared slot, then the outgoing member is parked. Other
/// inactive members are already parked and are deliberately left untouched.
final class WindowTabGroupSelectionExecutor: @unchecked Sendable {
    private let queue = DispatchQueue(
        label: "de.vossmedien.DisplayPilot.window-tab-selection",
        qos: .userInteractive
    )

    func execute(
        _ request: WindowTabGroupSelectionTransactionRequest,
        cancellation: WindowTabGroupAXTransactionCancellation
    ) async throws -> WindowTabGroupSelectionTransactionResult {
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

    func rollback(_ result: WindowTabGroupSelectionTransactionResult) async {
        await withCheckedContinuation { continuation in
            queue.async {
                Self.rollback(result.request)
                continuation.resume()
            }
        }
    }

    private static func perform(
        _ request: WindowTabGroupSelectionTransactionRequest,
        cancellation: WindowTabGroupAXTransactionCancellation
    ) throws -> WindowTabGroupSelectionTransactionResult {
        try cancellation.checkCancellation()
        guard !request.geometries.isEmpty else {
            throw WindowTabGroupWindowError.geometryRejected
        }
        WindowTabGroupAXTransactionSupport.configure(request.selectedWindow)
        if let outgoingWindow = request.outgoingWindow {
            WindowTabGroupAXTransactionSupport.configure(outgoingWindow)
        }

        do {
            guard WindowTabGroupAXTransactionSupport.setMinimized(
                false,
                window: request.selectedWindow,
                cancellation: cancellation
            ), let selectedFrame = WindowTabGroupAXTransactionSupport.applyFrame(
                      request.desiredFrame,
                      to: request.selectedWindow,
                      referenceFrame: request.desiredFrame,
                      geometries: request.geometries,
                      cancellation: cancellation
                  )
            else {
                throw WindowTabGroupWindowError.geometryRejected
            }
            try cancellation.checkCancellation()

            try cancellation.checkCancellation()
            _ = AXUIElementPerformAction(
                request.selectedWindow,
                kAXRaiseAction as CFString
            )
            try cancellation.checkCancellation()

            var parkedFrame: CGRect?
            if let outgoingWindow = request.outgoingWindow,
               let hideoutFrame = request.outgoingHideoutFrame {
                guard let confirmed = WindowTabGroupAXTransactionSupport.park(
                    outgoingWindow,
                    at: hideoutFrame,
                    destinationGeometry: request.destinationGeometry,
                    displayFrames: request.displayFrames,
                    cancellation: cancellation
                ) else {
                    throw WindowTabGroupWindowError.visibilityRejected
                }
                parkedFrame = confirmed
                try cancellation.checkCancellation()
            }

            return WindowTabGroupSelectionTransactionResult(
                selectedFrame: selectedFrame,
                outgoingFrame: parkedFrame,
                request: request,
                cancellation: cancellation
            )
        } catch {
            rollback(request)
            throw error
        }
    }

    private static func rollback(_ request: WindowTabGroupSelectionTransactionRequest) {
        _ = WindowTabGroupAXTransactionSupport.applyFrame(
            request.selectedReferenceFrame,
            to: request.selectedWindow,
            referenceFrame: request.selectedReferenceFrame,
            geometries: request.geometries
        )
        _ = WindowTabGroupAXTransactionSupport.setMinimized(
            request.selectedWasMinimized,
            window: request.selectedWindow
        )
        guard let outgoingWindow = request.outgoingWindow,
              let outgoingReferenceFrame = request.outgoingReferenceFrame
        else { return }
        _ = WindowTabGroupAXTransactionSupport.applyFrame(
            outgoingReferenceFrame,
            to: outgoingWindow,
            referenceFrame: outgoingReferenceFrame,
            geometries: request.geometries
        )
        if let outgoingWasMinimized = request.outgoingWasMinimized {
            _ = WindowTabGroupAXTransactionSupport.setMinimized(
                outgoingWasMinimized,
                window: outgoingWindow
            )
        }
    }
}
