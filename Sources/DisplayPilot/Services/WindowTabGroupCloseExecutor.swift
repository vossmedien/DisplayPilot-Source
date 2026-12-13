import ApplicationServices
import Foundation

struct WindowTabGroupCloseRequest: @unchecked Sendable {
    let window: AXUIElement
}

/// Performs the potentially blocking foreign-process Accessibility request off
/// the main actor. Pressing the native close button deliberately preserves the
/// target application's own save/discard confirmation flow.
final class WindowTabGroupCloseExecutor: @unchecked Sendable {
    private let queue = DispatchQueue(
        label: "de.vossmedien.DisplayPilot.window-tab-close",
        qos: .userInitiated
    )

    func close(
        _ request: WindowTabGroupCloseRequest,
        cancellation: WindowTabGroupAXTransactionCancellation
    ) async throws {
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                queue.async {
                    do {
                        try Self.perform(request, cancellation: cancellation)
                        continuation.resume()
                    } catch {
                        continuation.resume(throwing: error)
                    }
                }
            }
        } onCancel: {
            cancellation.cancel()
        }
    }

    private static func perform(
        _ request: WindowTabGroupCloseRequest,
        cancellation: WindowTabGroupAXTransactionCancellation
    ) throws {
        try cancellation.checkCancellation()
        WindowTabGroupAXTransactionSupport.configure(request.window)
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(
            request.window,
            kAXCloseButtonAttribute as CFString,
            &value
        ) == .success,
              let button = AXTypeSafety.element(from: value)
        else { throw WindowTabGroupWindowError.closeRejected }

        try cancellation.checkCancellation()
        WindowTabGroupAXTransactionSupport.configure(button)
        try cancellation.checkCancellation()
        guard AXUIElementPerformAction(
            button,
            kAXPressAction as CFString
        ) == .success else {
            throw WindowTabGroupWindowError.closeRejected
        }
        // The press is irreversible. Once the target accepted it, report success
        // even if revocation arrived concurrently so the caller can reconcile
        // the resulting close or save-dialog state instead of losing its intent.
    }
}
