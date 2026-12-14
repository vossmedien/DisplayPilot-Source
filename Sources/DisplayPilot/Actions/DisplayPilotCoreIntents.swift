import AppIntents
import Foundation

struct DisplayPilotPresentationIntent: AppIntent {
    static let title: LocalizedStringResource = "Präsentationsmodus steuern"
    static let description = IntentDescription("Aktiviert oder beendet den Privacy-Guard-Präsentationsmodus.")
    static let supportedModes: IntentModes = [.background, .foreground(.dynamic)]

    @Parameter(title: "Aktion", default: .toggle)
    var mode: DisplayPilotPresentationIntentMode

    static var parameterSummary: some ParameterSummary {
        Summary("Präsentationsmodus \(\.$mode)")
    }

    func perform() async throws -> some IntentResult & ProvidesDialog {
        let request: DisplayPilotActionRequest
        switch mode {
        case .activate: request = .setPresentationMode(isActive: true, duration: nil)
        case .deactivate: request = .setPresentationMode(isActive: false, duration: nil)
        case .toggle: request = .togglePresentationMode
        }
        let outcome = await MainActor.run { DisplayPilotActionRuntime.shared.execute(request) }
        guard outcome.succeeded else { throw DisplayPilotIntentError.failed(outcome.message) }
        return .result(dialog: "\(outcome.message)")
    }
}

struct DisplayPilotClipboardShelfIntent: AppIntent {
    static let title: LocalizedStringResource = "Zwischenablage öffnen"
    static let description = IntentDescription("Öffnet die DisplayPilot-Zwischenablage, sofern der Datenschutzmodus es erlaubt.")
    static let supportedModes: IntentModes = [.foreground(.dynamic)]

    func perform() async throws -> some IntentResult & ProvidesDialog {
        let outcome = await MainActor.run {
            DisplayPilotActionRuntime.shared.execute(.showClipboardShelf)
        }
        guard outcome.succeeded else { throw DisplayPilotIntentError.failed(outcome.message) }
        return .result(dialog: "\(outcome.message)")
    }
}

struct DisplayPilotClipboardCaptureIntent: AppIntent {
    static let title: LocalizedStringResource = "Zwischenablage-Aufnahme steuern"
    static let supportedModes: IntentModes = [.background, .foreground(.dynamic)]

    @Parameter(title: "Aktion", default: .pause)
    var mode: DisplayPilotClipboardCaptureIntentMode

    static var parameterSummary: some ParameterSummary {
        Summary("Zwischenablage-Aufnahme \(\.$mode)")
    }

    func perform() async throws -> some IntentResult & ProvidesDialog {
        let outcome = await MainActor.run {
            DisplayPilotActionRuntime.shared.execute(.setClipboardCapturePaused(mode == .pause))
        }
        guard outcome.succeeded else { throw DisplayPilotIntentError.failed(outcome.message) }
        return .result(dialog: "\(outcome.message)")
    }
}

struct DisplayPilotSmartPasteIntent: AppIntent {
    static let title: LocalizedStringResource = "Smart Paste"
    static let description = IntentDescription("Öffnet eine lokale Vorschau und fügt den Inhalt nach sicherer Zielprüfung ein.")
    static let supportedModes: IntentModes = [.foreground(.dynamic)]

    @Parameter(title: "Format", default: .automatic)
    var format: DisplayPilotSmartPasteIntentFormat

    static var parameterSummary: some ParameterSummary {
        Summary("Smart Paste mit \(\.$format)")
    }

    func perform() async throws -> some IntentResult & ProvidesDialog {
        let outcome = await MainActor.run {
            DisplayPilotActionRuntime.shared.execute(.showSmartPaste(format: format.format))
        }
        guard outcome.succeeded else { throw DisplayPilotIntentError.failed(outcome.message) }
        return .result(dialog: "\(outcome.message)")
    }
}

struct DisplayPilotUndoWorkspaceIntent: AppIntent {
    static let title: LocalizedStringResource = "Workspace rückgängig machen"
    static let description = IntentDescription("Stellt den Zustand vor dem letzten DisplayPilot-Workspace-Wechsel wieder her.")
    static let supportedModes: IntentModes = [.background, .foreground(.dynamic)]

    func perform() async throws -> some IntentResult & ProvidesDialog {
        try await performDisplayPilotCoreIntent(.undoWorkspace)
    }
}

struct DisplayPilotSnapFocusedWindowIntent: AppIntent {
    static let title: LocalizedStringResource = "Fokussiertes Fenster anordnen"
    static let description = IntentDescription("Ordnet das aktuell fokussierte Fenster mit der bestehenden DisplayPilot-Fensterlogik an.")
    static let supportedModes: IntentModes = [.background, .foreground(.dynamic)]

    @Parameter(title: "Anordnung", default: .center)
    var arrangement: DisplayPilotWindowArrangement

    static var parameterSummary: some ParameterSummary {
        Summary("Fokussiertes Fenster \(\.$arrangement)")
    }

    func perform() async throws -> some IntentResult & ProvidesDialog {
        try await performDisplayPilotCoreIntent(.snapFocusedWindow(arrangement.action), waitsForCompletion: true)
    }
}

struct DisplayPilotAlwaysAwakeIntent: AppIntent {
    static let title: LocalizedStringResource = "Mac wach halten"
    static let description = IntentDescription("Aktiviert oder beendet DisplayPilots konfiguriertes Wachhalten.")
    static let supportedModes: IntentModes = [.background, .foreground(.dynamic)]

    @Parameter(title: "Aktion", default: .start)
    var mode: DisplayPilotAlwaysAwakeIntentMode

    static var parameterSummary: some ParameterSummary {
        Summary("Mac wach halten \(\.$mode)")
    }

    func perform() async throws -> some IntentResult & ProvidesDialog {
        try await performDisplayPilotCoreIntent(.setAlwaysAwake(mode == .start))
    }
}

struct DisplayPilotPickColorIntent: AppIntent {
    static let title: LocalizedStringResource = "Farbe aufnehmen"
    static let description = IntentDescription("Startet die lokale DisplayPilot-Farbpipette.")
    static let supportedModes: IntentModes = [.foreground(.dynamic)]

    func perform() async throws -> some IntentResult & ProvidesDialog {
        try await performDisplayPilotCoreIntent(
            .runExtension(extensionID: .colorSampler, commandID: .pickColor),
            waitsForCompletion: true
        )
    }
}

struct DisplayPilotCaptureScreenTextIntent: AppIntent {
    static let title: LocalizedStringResource = "Bildschirmtext erfassen"
    static let description = IntentDescription("Startet die lokale Bildschirmtext- und OCR-Erfassung.")
    static let supportedModes: IntentModes = [.foreground(.dynamic)]

    func perform() async throws -> some IntentResult & ProvidesDialog {
        try await performDisplayPilotCoreIntent(
            .runExtension(extensionID: .screenTextCapture, commandID: .captureText),
            waitsForCompletion: true
        )
    }
}

struct DisplayPilotWindowSwitcherIntent: AppIntent {
    static let title: LocalizedStringResource = "Fensterwechsler öffnen"
    static let supportedModes: IntentModes = [.foreground(.dynamic)]

    func perform() async throws -> some IntentResult & ProvidesDialog {
        let outcome = await MainActor.run {
            DisplayPilotActionRuntime.shared.execute(.showWindowSwitcher)
        }
        guard outcome.succeeded else { throw DisplayPilotIntentError.failed(outcome.message) }
        return .result(dialog: "\(outcome.message)")
    }
}

struct DisplayPilotOpenSettingsIntent: AppIntent {
    static let title: LocalizedStringResource = "DisplayPilot-Einstellungen öffnen"
    static let description = IntentDescription("Öffnet DisplayPilot direkt im ausgewählten Einstellungsbereich.")
    static let supportedModes: IntentModes = [.foreground(.immediate)]

    @Parameter(title: "Bereich", default: .general)
    var section: DisplayPilotSettingsIntentSection

    static var parameterSummary: some ParameterSummary {
        Summary("DisplayPilot-Einstellungen \(\.$section) öffnen")
    }

    func perform() async throws -> some IntentResult {
        let outcome = await MainActor.run {
            DisplayPilotActionRuntime.shared.execute(.openSettings(section.section))
        }
        guard outcome.succeeded else { throw DisplayPilotIntentError.failed(outcome.message) }

        // Opening the requested settings pane is already the visible result.
        // A returned dialog keeps the Shortcuts runner alive after this intent
        // has completed, even though DisplayPilot is ready for interaction.
        return .result()
    }
}

enum DisplayPilotIntentError: LocalizedError {
    case failed(String)

    var errorDescription: String? {
        guard case .failed(let message) = self else { return nil }
        return message
    }
}

private func performDisplayPilotCoreIntent(
    _ request: DisplayPilotActionRequest,
    waitsForCompletion: Bool = false
) async throws -> some IntentResult & ProvidesDialog {
    let outcome = if waitsForCompletion {
        await DisplayPilotActionRuntime.shared.executeAwaitingCompletion(request)
    } else {
        await MainActor.run { DisplayPilotActionRuntime.shared.execute(request) }
    }
    guard outcome.succeeded else { throw DisplayPilotIntentError.failed(outcome.message) }
    return .result(dialog: "\(outcome.message)")
}
