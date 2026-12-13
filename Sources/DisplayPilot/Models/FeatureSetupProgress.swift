import Foundation

/// Local setup progress, deliberately excluded from the settings backup format.
struct FeatureSetupProgress: Codable, Equatable, Sendable {
    var automaticallyPresents = true
    var isCompleted = false
    var completedAt: Date?
    var page: FeatureSetupPage = .welcome
    var selectedIDs: Set<DisplayPilotFeatureID>?
    var clipboardConsent = false
    var acceptedExtensionVersions: [String: Int] = [:]
}

enum FeatureSetupPage: String, Codable, CaseIterable, Identifiable, Sendable {
    case welcome, displays, windows, clipboard, tools, permissions, summary

    var id: String { rawValue }
    var index: Int { Self.allCases.firstIndex(of: self) ?? 0 }
    var title: String {
        switch self {
        case .welcome: L10n.string("onboarding.step.welcome", "Willkommen")
        case .displays: L10n.string("onboarding.step.displays", "Displays & Audio")
        case .windows: L10n.string("onboarding.step.windows", "Fenster")
        case .clipboard: L10n.string("onboarding.step.clipboard", "Zwischenablage")
        case .tools: L10n.string("onboarding.step.tools", "Werkzeuge")
        case .permissions: L10n.string("onboarding.step.permissions", "Berechtigungen")
        case .summary: L10n.string("onboarding.step.summary", "Bereit")
        }
    }

    var headline: String {
        switch self {
        case .welcome: L10n.string("onboarding.headline.welcome", "Dein Mac. Deine Werkzeuge.")
        case .displays: L10n.string("onboarding.headline.displays", "Alles an deinem Arbeitsplatz")
        case .windows: L10n.string("onboarding.headline.windows", "Ein guter Platz für jedes Fenster")
        case .clipboard: L10n.string("onboarding.headline.clipboard", "Gute Ideen bleiben griffbereit")
        case .tools: L10n.string("onboarding.headline.tools", "Kleine Helfer, große Möglichkeiten")
        case .permissions: L10n.string("onboarding.headline.permissions", "Du entscheidest über den Zugriff")
        case .summary: L10n.string("onboarding.headline.summary", "Dein DisplayPilot ist bereit")
        }
    }

    var detail: String {
        switch self {
        case .welcome:
            L10n.string("onboarding.detail.welcome", "DisplayPilot lebt in deiner Menüleiste. Wähle in wenigen Schritten die Funktionen, die deinen Alltag leichter machen. Du kannst alles später in den Einstellungen anpassen.")
        case .displays:
            L10n.string("onboarding.detail.displays", "Ordne deine Displays, passe Helligkeit und Ton an. Hardwarefunktionen hängen von den Fähigkeiten deiner angeschlossenen Geräte ab.")
        case .windows:
            L10n.string("onboarding.detail.windows", "Ordnen, wechseln oder gruppieren: Wähle, wie du mit deinen Fenstern arbeiten möchtest.")
        case .clipboard:
            L10n.string("onboarding.detail.clipboard", "Ein lokaler, verschlüsselter Verlauf macht Kopiertes wieder nutzbar. Verlauf und zusätzliche Verarbeitung sind deine bewusste Entscheidung.")
        case .tools:
            L10n.string("onboarding.detail.tools", "Ergänze deinen Arbeitsplatz um passende Werkzeuge. Das Aktivieren startet noch keine Aufnahme, Automation oder Workspace-Szene.")
        case .permissions:
            L10n.string("onboarding.detail.permissions", "Hier stehen nur die erforderlichen Freigaben deiner Auswahl. Du kannst sie jetzt erlauben oder später einrichten. Ohne Freigabe bleibt die betroffene Funktion eingeschränkt.")
        case .summary:
            L10n.string("onboarding.detail.summary", "Prüfe deine Auswahl. Erst „Auswahl übernehmen“ aktiviert die Funktionen. Deine übrigen Einstellungen und gespeicherten Inhalte bleiben erhalten.")
        }
    }

    static func containing(_ descriptor: DisplayPilotFeatureDescriptor) -> Self {
        if [.appVolume, .multiOutputAudio, .focusedBrightnessKeys, .focusedVolumeKeys]
            .contains(descriptor.id) { return .displays }
        switch descriptor.category {
        case .displays: return .displays
        case .windows: return .windows
        case .clipboard: return .clipboard
        default: return .tools
        }
    }
}
