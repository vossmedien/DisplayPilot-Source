import AppIntents
import AppKit
import Foundation

/// Shortcuts/Siri: set one app's own volume.
struct DisplayPilotSetAppVolumeIntent: AppIntent {
    static let title: LocalizedStringResource = "App-Lautstärke festlegen"
    static let description = IntentDescription("Stellt die Lautstärke einer einzelnen App in DisplayPilot ein.")
    static let supportedModes: IntentModes = [.background]

    @Parameter(title: "App", description: "Name oder Bundle-ID der App") var app: String
    @Parameter(title: "Lautstärke in Prozent", default: 50, inclusiveRange: (0, 150)) var percent: Int

    static var parameterSummary: some ParameterSummary {
        Summary("\(\.$app) auf \(\.$percent) Prozent")
    }

    func perform() async throws -> some IntentResult & ProvidesDialog {
        try await performAppVolumeIntent(app: app) { bundle, name in
            AppVolumeAutomationCommand(bundleIdentifier: bundle, appName: name, mode: .setLevel, level: Double(percent) / 100)
        }
    }
}

/// Shortcuts/Siri: mute or unmute one app.
struct DisplayPilotMuteAppIntent: AppIntent {
    static let title: LocalizedStringResource = "App stumm schalten"
    static let description = IntentDescription("Schaltet eine einzelne App in DisplayPilot stumm oder wieder an.")
    static let supportedModes: IntentModes = [.background]

    @Parameter(title: "App", description: "Name oder Bundle-ID der App") var app: String
    @Parameter(title: "Stumm", default: true) var muted: Bool

    static var parameterSummary: some ParameterSummary {
        Summary("\(\.$app) stumm: \(\.$muted)")
    }

    func perform() async throws -> some IntentResult & ProvidesDialog {
        try await performAppVolumeIntent(app: app) { bundle, name in
            AppVolumeAutomationCommand(bundleIdentifier: bundle, appName: name, mode: muted ? .mute : .unmute, level: 1)
        }
    }
}

private func performAppVolumeIntent(
    app: String,
    command: @escaping @Sendable (String, String) -> AppVolumeAutomationCommand
) async throws -> some IntentResult & ProvidesDialog {
    let request: DisplayPilotActionRequest? = await MainActor.run {
        AppVolumeIntentResolver.resolve(app).map { .setAppVolume(command($0.bundleIdentifier, $0.name)) }
    }
    guard let request else {
        throw DisplayPilotIntentError.failed(L10n.string("appVolume.intent.unknownApp", "Diese App ist nicht bekannt. Nutze ihren Namen oder ihre Bundle-ID."))
    }
    let outcome = await DisplayPilotActionRuntime.shared.executeAwaitingCompletion(request)
    guard outcome.succeeded else { throw DisplayPilotIntentError.failed(outcome.message) }
    return .result(dialog: "\(outcome.message)")
}

@MainActor
enum AppVolumeIntentResolver {
    /// Matches a typed name or bundle ID against known and running apps.
    static func resolve(_ query: String) -> (bundleIdentifier: String, name: String)? {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !needle.isEmpty else { return nil }
        let known = AppVolumeStore.shared?.selectableApps ?? []
        let running = NSWorkspace.shared.runningApplications.compactMap { app in
            app.bundleIdentifier.map { ($0, app.localizedName ?? $0) }
        }
        let candidates = known + running
        func folded(_ value: String) -> String {
            value.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current)
        }
        return candidates.first { folded($0.0) == folded(needle) }
            ?? candidates.first { folded($0.1) == folded(needle) }
            ?? candidates.first { folded($0.1).hasPrefix(folded(needle)) }
    }
}
