import AppIntents
import Foundation

struct DisplayPilotApplyWorkspaceIntent: AppIntent {
    static let title: LocalizedStringResource = "Workspace anwenden"
    static let supportedModes: IntentModes = [.foreground(.dynamic)]
    @Parameter(title: "Workspace") var workspace: DisplayPilotWorkspaceEntity

    static var parameterSummary: some ParameterSummary {
        Summary("Workspace \(\.$workspace) anwenden")
    }

    func perform() async throws -> some IntentResult & ProvidesDialog {
        try await performDisplayPilotIntent(.applyWorkspace(profileID: workspace.id))
    }
}

struct DisplayPilotApplyDisplayPresetIntent: AppIntent {
    static let title: LocalizedStringResource = "Display-Preset anwenden"
    static let supportedModes: IntentModes = [.background]
    @Parameter(title: "Display-Preset") var preset: DisplayPilotDisplayPresetEntity

    static var parameterSummary: some ParameterSummary {
        Summary("Display-Preset \(\.$preset) anwenden")
    }

    func perform() async throws -> some IntentResult {
        let outcome = await DisplayPilotActionRuntime.shared.executeAwaitingCompletion(
            .applyDisplayPreset(presetID: preset.id)
        )
        guard outcome.succeeded else { throw DisplayPilotIntentError.failed(outcome.message) }

        // This intent runs purely in the background. Returning a dialog kept the
        // Shortcuts runner alive long after the display operation had completed.
        return .result()
    }
}

struct DisplayPilotSwitchInputIntent: AppIntent {
    static let title: LocalizedStringResource = "Monitor-Input wechseln"
    static let description = IntentDescription("Wechselt verbundene Monitore auf ein konfiguriertes Input-Profil.")
    static let supportedModes: IntentModes = [.foreground(.dynamic)]
    @Parameter(title: "Input-Profil") var profile: DisplayPilotInputProfileEntity

    static var parameterSummary: some ParameterSummary {
        Summary("Monitor-Input mit \(\.$profile) wechseln")
    }

    func perform() async throws -> some IntentResult & ProvidesDialog {
        try await performDisplayPilotIntent(.switchInput(profileID: profile.id))
    }
}

struct DisplayPilotRestoreWindowLayoutIntent: AppIntent {
    static let title: LocalizedStringResource = "Fensterlayout wiederherstellen"
    static let supportedModes: IntentModes = [.foreground(.dynamic)]
    @Parameter(title: "Fensterlayout") var layout: DisplayPilotWindowLayoutEntity

    static var parameterSummary: some ParameterSummary {
        Summary("Fensterlayout \(\.$layout) wiederherstellen")
    }

    func perform() async throws -> some IntentResult & ProvidesDialog {
        try await performDisplayPilotIntent(.restoreWindowLayout(snapshotID: layout.id))
    }
}

struct DisplayPilotFocusWindowIntent: AppIntent {
    static let title: LocalizedStringResource = "Fenster fokussieren"
    static let supportedModes: IntentModes = [.foreground(.dynamic)]
    @Parameter(title: "Fenster") var window: DisplayPilotWindowEntity

    static var parameterSummary: some ParameterSummary {
        Summary("Fenster \(\.$window) fokussieren")
    }

    func perform() async throws -> some IntentResult & ProvidesDialog {
        try await performDisplayPilotIntent(.focusWindow(itemID: window.id))
    }
}

struct DisplayPilotRunAutomationIntent: AppIntent {
    static let title: LocalizedStringResource = "Automation ausführen"
    static let supportedModes: IntentModes = [.foreground(.dynamic)]
    @Parameter(title: "Automation") var automation: DisplayPilotAutomationEntity

    static var parameterSummary: some ParameterSummary {
        Summary("Automation \(\.$automation) ausführen")
    }

    func perform() async throws -> some IntentResult & ProvidesDialog {
        try await performDisplayPilotIntent(.runAutomation(ruleID: automation.id))
    }
}

private func performDisplayPilotIntent(
    _ request: DisplayPilotActionRequest
) async throws -> some IntentResult & ProvidesDialog {
    let outcome = await DisplayPilotActionRuntime.shared.executeAwaitingCompletion(request)
    guard outcome.succeeded else { throw DisplayPilotIntentError.failed(outcome.message) }
    return .result(dialog: "\(outcome.message)")
}
