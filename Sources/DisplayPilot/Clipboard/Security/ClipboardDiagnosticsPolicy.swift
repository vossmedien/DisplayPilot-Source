import Foundation

enum ClipboardDiagnosticEvent: String, CaseIterable, Sendable {
    case shelfHotKeyRegistrationFailed = "Clipboard shelf hotkey registration failed"
    case textExpansionFailed = "Clipboard text expansion failed"

    var message: String { rawValue }
}

@MainActor
enum ClipboardDiagnosticsPolicy {
    static func record(_ event: ClipboardDiagnosticEvent) {
        DiagnosticsEventStore.shared.recordError(
            source: "Clipboard",
            message: event.message
        )
    }
}
