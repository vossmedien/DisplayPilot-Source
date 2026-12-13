import Foundation

enum SmartPasteTargetKind: String, Codable, CaseIterable, Sendable {
    case terminal
    case ide
    case mail
    case browserForm
    case textEditor
    case spreadsheet
    case other
}

enum SmartPasteInvocationSurfacePolicy {
    private static let bundleIdentifiers: Set<String> = [
        "com.apple.shortcuts",
        "com.apple.Spotlight"
    ]

    static func preservesPreviousDestination(for bundleIdentifier: String?) -> Bool {
        bundleIdentifier.map(Self.bundleIdentifiers.contains) ?? false
    }
}

enum SmartPasteEditableTargetPolicy {
    private static let standardEditableRoles: Set<String> = [
        "AXTextField",
        "AXTextArea",
        "AXComboBox"
    ]

    static func allows(
        role: String,
        kind: SmartPasteTargetKind,
        isValueSettable: Bool,
        hasSingleSelectedSpreadsheetCell: Bool = false
    ) -> Bool {
        if standardEditableRoles.contains(role) { return isValueSettable }
        if role == "AXWebArea" {
            return isValueSettable && (kind == .mail || kind == .browserForm)
        }
        if role == "AXCell" || role == "AXTable" {
            return kind == .spreadsheet && hasSingleSelectedSpreadsheetCell
        }
        return false
    }
}

enum SmartPasteFormat: String, Codable, CaseIterable, Identifiable, Sendable {
    case automatic
    case plainText
    case cleanWhitespace
    case uppercase
    case lowercase
    case prettyJSON
    case minifiedJSON
    case markdownLink
    case urlEncoded
    case cleanURL
    case joinLines
    case joinComma
    case joinTab
    case listCSV
    case listTSV
    case ocrTableTSV
    case codeBlock
    case translate
    case shorten
    case summarize
    case professionalTone

    var id: String { rawValue }

    var usesLocalModel: Bool {
        switch self {
        case .translate, .shorten, .summarize, .professionalTone: true
        default: false
        }
    }
}

struct SmartPasteSettings: Codable, Equatable, Sendable {
    var isEnabled: Bool
    var allowsLocalModel: Bool
    var usesSafeQuickMode: Bool
    var maximumInputBytes: Int
    var modelTimeoutSeconds: Double

    init(
        isEnabled: Bool = false,
        allowsLocalModel: Bool = false,
        usesSafeQuickMode: Bool = false,
        maximumInputBytes: Int = 1 * 1_024 * 1_024,
        modelTimeoutSeconds: Double = 10
    ) {
        self.isEnabled = isEnabled
        self.allowsLocalModel = allowsLocalModel
        self.usesSafeQuickMode = usesSafeQuickMode
        self.maximumInputBytes = maximumInputBytes
        self.modelTimeoutSeconds = modelTimeoutSeconds
    }

    func normalized() -> SmartPasteSettings {
        var value = self
        value.maximumInputBytes = min(max(maximumInputBytes, 1_024), 20 * 1_024 * 1_024)
        value.modelTimeoutSeconds = min(max(modelTimeoutSeconds, 2), 30)
        return value
    }
}

struct SmartPasteTargetContext: Equatable, Sendable {
    var destination: PasteDestinationContext
    var applicationName: String
    var bundleIdentifier: String
    var kind: SmartPasteTargetKind
    var focusedRole: String
}

struct SmartPastePreview: Equatable, Sendable {
    var sourceText: String
    var outputText: String
    var sourceFormat: String
    var targetFormat: String
    var targetApplication: String
    var targetKind: SmartPasteTargetKind
    var containsLikelySecret: Bool
    var requiresTerminalConfirmation: Bool
}

enum SmartPasteError: LocalizedError, Equatable, Sendable {
    case disabled
    case presentationModeActive
    case noText
    case inputTooLarge
    case accessibilityRequired
    case unsafeTarget
    case applicationBlocked
    case processingDisabled
    case localModelDisabled
    case localModelUnavailable
    case secretCannotUseModel
    case modelTimedOut
    case modelChangedLanguage
    case outputTooLarge
    case destinationChanged
    case cleanURLUnavailable
    case pasteboardWriteFailed
    case pasteFailed

    var errorDescription: String? {
        switch self {
        case .disabled: L10n.string("smartPaste.error.disabled", "Smart Paste ist deaktiviert.")
        case .presentationModeActive: L10n.string("smartPaste.error.presentation", "Smart Paste bleibt im Präsentationsmodus geschlossen.")
        case .noText: L10n.string("smartPaste.error.noText", "Die Zwischenablage enthält keinen verarbeitbaren Text.")
        case .inputTooLarge: L10n.string("smartPaste.error.inputTooLarge", "Der Inhalt überschreitet das konfigurierte Größenlimit.")
        case .accessibilityRequired: L10n.string("smartPaste.error.accessibility", "Smart Paste benötigt Bedienungshilfen-Zugriff für die sichere Fokusprüfung.")
        case .unsafeTarget: L10n.string("smartPaste.error.unsafeTarget", "Das fokussierte Feld ist geschützt oder nicht eindeutig editierbar. Es wurde nichts verändert.")
        case .applicationBlocked: L10n.string("smartPaste.error.applicationBlocked", "Smart Paste ist für diese App nicht erlaubt.")
        case .processingDisabled: L10n.string("smartPaste.error.processingDisabled", "Diese App-Regel verbietet die Verarbeitung.")
        case .localModelDisabled: L10n.string("smartPaste.error.modelDisabled", "Lokale Modellverarbeitung ist für diese App nicht freigegeben.")
        case .localModelUnavailable: L10n.string("smartPaste.error.modelUnavailable", "Apple Intelligence ist auf diesem Mac derzeit nicht verfügbar. Deterministische Funktionen bleiben nutzbar.")
        case .secretCannotUseModel: L10n.string("smartPaste.error.secretModel", "Ein möglicher Secret-Inhalt wurde erkannt und wird niemals an ein Modell übergeben.")
        case .modelTimedOut: L10n.string("smartPaste.error.modelTimeout", "Die lokale Modellverarbeitung wurde nach dem Zeitlimit abgebrochen.")
        case .modelChangedLanguage: L10n.string("smartPaste.error.modelLanguage", "Das lokale Modell hat die Sprache unerwartet geändert. Es wurde nichts eingefügt.")
        case .outputTooLarge: L10n.string("smartPaste.error.outputTooLarge", "Das Ergebnis überschreitet das sichere Größenlimit.")
        case .destinationChanged: L10n.string("smartPaste.error.destinationChanged", "Die Ziel-App oder der Fokus hat sich geändert. Es wurde nichts eingefügt.")
        case .cleanURLUnavailable: L10n.string("smartPaste.error.cleanURLUnavailable", "Clean URL ist derzeit nicht verfügbar. Es wurde nichts verändert.")
        case .pasteboardWriteFailed: L10n.string("smartPaste.error.pasteboard", "Das Pasteboard konnte nicht sicher geschrieben werden.")
        case .pasteFailed: L10n.string("smartPaste.error.paste", "Das native Einfügen ist fehlgeschlagen; das vorherige Pasteboard wurde wiederhergestellt.")
        }
    }
}
