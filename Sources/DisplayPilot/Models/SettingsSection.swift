import Foundation

enum SettingsSection: String, CaseIterable, Identifiable {
    case controlCenter
    case general
    case permissions
    case menuBar
    case workspaces
    case displays
    case inputs
    case audio
    case windowSwitcher
    case clipboard
    case extensions
    case windows
    case automation
    case shortcuts
    case migration
    case diagnostics
    case license

    var id: String { rawValue }

    var requiresActiveProductAccess: Bool {
        switch self {
        case .permissions, .extensions, .diagnostics, .license:
            false
        default:
            true
        }
    }

    var title: String {
        switch self {
        case .controlCenter: L10n.string("settings.section.controlCenter", "Übersicht")
        case .general: L10n.string("settings.section.general", "Allgemein")
        case .permissions: L10n.string("settings.section.permissions", "Berechtigungen")
        case .menuBar: L10n.string("settings.section.menuBar", "Menüleiste")
        case .workspaces: L10n.string("settings.section.workspaces", "Szenen & Arbeitsplätze")
        case .displays: L10n.string("settings.section.displays", "Displays")
        case .inputs: L10n.string("settings.section.inputs", "Inputs")
        case .audio: L10n.string("settings.section.audio", "Audio")
        case .windowSwitcher: L10n.string("settings.section.windowSwitcher", "Fensterwechsel")
        case .clipboard: L10n.string("settings.section.clipboard", "Zwischenablage")
        case .extensions: L10n.string("settings.section.extensions", "Funktionsbaukasten")
        case .windows: L10n.string("settings.section.windows", "Fenster")
        case .automation: L10n.string("settings.section.automation", "Automation")
        case .shortcuts: L10n.string("settings.section.shortcuts", "Shortcuts")
        case .migration: L10n.string("settings.section.migration", "Migration")
        case .diagnostics: L10n.string("settings.section.diagnostics", "Diagnose")
        case .license: L10n.string("settings.section.license", "Lizenz & Updates")
        }
    }

    var subtitle: String {
        switch self {
        case .controlCenter:
            L10n.string(
                "settings.section.controlCenter.detail",
                "Aktive Szene, Schnellsteuerung und klarer Systemstatus."
            )
        case .workspaces:
            L10n.string(
                "settings.section.workspaces.detail",
                "Szenen, gespeicherte Setups und Automationspläne bearbeiten."
            )
        case .general: L10n.string("settings.section.general.detail", "Start, Wachhalten und Basisverhalten.")
        case .permissions: L10n.string("settings.section.permissions.detail", "Datenschutz, Login Items und Netzwerkzugriff.")
        case .menuBar: L10n.string("settings.section.menuBar.detail", "Statussymbole, Gruppen und Regeln pro Display.")
        case .displays: L10n.string("settings.section.displays.detail", "Hardware, Namen, Skalierung und Power-Strategien.")
        case .inputs: L10n.string("settings.section.inputs.detail", "Monitor-Inputs, Geräteprofile und LG webOS.")
        case .audio: L10n.string("settings.section.audio.detail", "Lautstärke pro App, gemeinsame Wiedergabe und Ausgabegeräte.")
        case .windowSwitcher: L10n.string("settings.section.windowSwitcher.detail", "Fensterwechsler mit Vorschauen, Suche und Aktionen.")
        case .clipboard: L10n.string("settings.section.clipboard.detail", "Verlauf, Schnellzugriff, Datenschutz und direktes Einsetzen.")
        case .extensions: L10n.string("settings.section.extensions.detail", "Funktionen modular aktivieren, Laufzeit, Energie, Abhängigkeiten und Zugriff prüfen.")
        case .windows: L10n.string("settings.section.windows.detail", "Fenster holen, speichern, zurückschicken und snappen.")
        case .automation: L10n.string("settings.section.automation.detail", "Trigger, Bedingungen und Aktionen.")
        case .shortcuts: L10n.string("settings.section.shortcuts.detail", "Globale Tastenkombinationen.")
        case .migration: L10n.string("settings.section.migration.detail", "Einstellungen aus bestehenden Tools übernehmen.")
        case .diagnostics: L10n.string("settings.section.diagnostics.detail", "DDC/CI, Fehler und technische Prüfungen.")
        case .license: L10n.string("settings.section.license.detail", "Trial, Aktivierung, Geräte und signierte Updates.")
        }
    }

    var systemImage: String {
        switch self {
        case .controlCenter: "switch.2"
        case .general: "gearshape"
        case .permissions: "checkmark.shield"
        case .menuBar: "menubar.rectangle"
        case .workspaces: "rectangle.connected.to.line.below"
        case .displays: "display.2"
        case .inputs: "cable.connector"
        case .audio: "hifispeaker.2"
        case .windowSwitcher: "rectangle.stack"
        case .clipboard: "doc.on.clipboard"
        case .extensions: "puzzlepiece.extension"
        case .windows: "rectangle.on.rectangle"
        case .automation: "bolt.badge.automatic"
        case .shortcuts: "keyboard"
        case .migration: "tray.and.arrow.down"
        case .diagnostics: "waveform.path.ecg"
        case .license: "key.viewfinder"
        }
    }
}
