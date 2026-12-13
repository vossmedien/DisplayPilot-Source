import AppIntents

enum DisplayPilotPresentationIntentMode: String, AppEnum {
    case activate
    case deactivate
    case toggle

    static let typeDisplayRepresentation = TypeDisplayRepresentation(name: "Modus")
    static let caseDisplayRepresentations: [Self: DisplayRepresentation] = [
        .activate: "Aktivieren",
        .deactivate: "Beenden",
        .toggle: "Umschalten"
    ]
}

enum DisplayPilotClipboardCaptureIntentMode: String, AppEnum {
    case pause
    case resume

    static let typeDisplayRepresentation = TypeDisplayRepresentation(name: "Aufnahme")
    static let caseDisplayRepresentations: [Self: DisplayRepresentation] = [
        .pause: "Pausieren",
        .resume: "Fortsetzen"
    ]
}

enum DisplayPilotAlwaysAwakeIntentMode: String, AppEnum {
    case start
    case stop

    static let typeDisplayRepresentation = TypeDisplayRepresentation(name: "Wachhalten")
    static let caseDisplayRepresentations: [Self: DisplayRepresentation] = [
        .start: "Aktivieren",
        .stop: "Beenden"
    ]
}

enum DisplayPilotWindowArrangement: String, AppEnum {
    case leftHalf
    case rightHalf
    case topHalf
    case bottomHalf
    case center
    case maximize
    case nextDisplay
    case previousDisplay

    static let typeDisplayRepresentation = TypeDisplayRepresentation(name: "Fensteranordnung")
    static let caseDisplayRepresentations: [Self: DisplayRepresentation] = [
        .leftHalf: "Links",
        .rightHalf: "Rechts",
        .topHalf: "Oben",
        .bottomHalf: "Unten",
        .center: "Zentrieren",
        .maximize: "Maximieren",
        .nextDisplay: "Nächstes Display",
        .previousDisplay: "Vorheriges Display"
    ]

    var action: WindowSnapAction { WindowSnapAction(rawValue: rawValue) ?? .center }
}

enum DisplayPilotSmartPasteIntentFormat: String, AppEnum {
    case automatic
    case plainText
    case cleanWhitespace
    case prettyJSON
    case minifiedJSON
    case markdownLink
    case listCSV
    case listTSV
    case ocrTableTSV
    case codeBlock
    case translate
    case shorten
    case summarize
    case professionalTone

    static let typeDisplayRepresentation = TypeDisplayRepresentation(name: "Smart-Paste-Format")
    static let caseDisplayRepresentations: [Self: DisplayRepresentation] = [
        .automatic: "Automatisch",
        .plainText: "Reiner Text",
        .cleanWhitespace: "Whitespace bereinigen",
        .prettyJSON: "JSON formatieren",
        .minifiedJSON: "JSON minimieren",
        .markdownLink: "Markdown-Link",
        .listCSV: "Liste als CSV",
        .listTSV: "Liste als TSV",
        .ocrTableTSV: "OCR-Tabelle als TSV",
        .codeBlock: "Codeblock",
        .translate: "Übersetzen",
        .shorten: "Kürzen",
        .summarize: "Zusammenfassen",
        .professionalTone: "Professioneller Ton"
    ]

    var format: SmartPasteFormat { SmartPasteFormat(rawValue: rawValue) ?? .automatic }
}

enum DisplayPilotSettingsIntentSection: String, AppEnum {
    case general
    case permissions
    case menuBar
    case workspaces
    case displays
    case inputs
    case windowSwitcher
    case clipboard
    case extensions
    case windows
    case automation
    case shortcuts
    case migration
    case diagnostics

    static let typeDisplayRepresentation = TypeDisplayRepresentation(name: "Einstellungsbereich")
    static let caseDisplayRepresentations: [Self: DisplayRepresentation] = [
        .general: "Allgemein",
        .permissions: "Berechtigungen",
        .menuBar: "Menüleiste",
        .workspaces: "Workspaces",
        .displays: "Displays",
        .inputs: "Inputs",
        .windowSwitcher: "Fensterwechsel",
        .clipboard: "Zwischenablage",
        .extensions: "Erweiterungen",
        .windows: "Fenster",
        .automation: "Automation",
        .shortcuts: "Shortcuts",
        .migration: "Migration",
        .diagnostics: "Diagnose"
    ]

    var section: SettingsSection { SettingsSection(rawValue: rawValue) ?? .general }
}
