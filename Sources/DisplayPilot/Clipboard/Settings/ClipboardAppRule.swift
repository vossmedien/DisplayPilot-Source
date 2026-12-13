import Foundation

enum ClipboardAppPasteMode: String, CaseIterable, Codable, Identifiable, Sendable {
    case inherit
    case preserveFormatting
    case plainText
    case copyOnly

    var id: String { rawValue }
}

struct ClipboardAppRule: Codable, Equatable, Identifiable, Sendable {
    var bundleIdentifier: String
    var displayName: String
    var capturesHistory: Bool
    var allowsOCR: Bool
    var allowsTextExpansion: Bool
    var allowsShelfShortcut: Bool
    var pasteMode: ClipboardAppPasteMode
    var smartPasteDefaultFormat: SmartPasteFormat
    var allowsSmartPaste: Bool
    var allowsSmartPasteLocalModel: Bool
    var smartPasteAlwaysShowsPreview: Bool
    var neverProcessesSmartPaste: Bool

    var id: String { bundleIdentifier }

    init(
        bundleIdentifier: String,
        displayName: String,
        capturesHistory: Bool = true,
        allowsOCR: Bool = true,
        allowsTextExpansion: Bool = true,
        allowsShelfShortcut: Bool = true,
        pasteMode: ClipboardAppPasteMode = .inherit,
        smartPasteDefaultFormat: SmartPasteFormat = .automatic,
        allowsSmartPaste: Bool = true,
        allowsSmartPasteLocalModel: Bool = false,
        smartPasteAlwaysShowsPreview: Bool = true,
        neverProcessesSmartPaste: Bool = false
    ) {
        self.bundleIdentifier = bundleIdentifier
        self.displayName = displayName
        self.capturesHistory = capturesHistory
        self.allowsOCR = allowsOCR
        self.allowsTextExpansion = allowsTextExpansion
        self.allowsShelfShortcut = allowsShelfShortcut
        self.pasteMode = pasteMode
        self.smartPasteDefaultFormat = smartPasteDefaultFormat
        self.allowsSmartPaste = allowsSmartPaste
        self.allowsSmartPasteLocalModel = allowsSmartPasteLocalModel
        self.smartPasteAlwaysShowsPreview = smartPasteAlwaysShowsPreview
        self.neverProcessesSmartPaste = neverProcessesSmartPaste
    }

    private enum CodingKeys: String, CodingKey {
        case bundleIdentifier, displayName, capturesHistory, allowsOCR, allowsTextExpansion
        case allowsShelfShortcut, pasteMode, smartPasteDefaultFormat, allowsSmartPaste
        case allowsSmartPasteLocalModel, smartPasteAlwaysShowsPreview, neverProcessesSmartPaste
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        bundleIdentifier = try container.decode(String.self, forKey: .bundleIdentifier)
        displayName = try container.decode(String.self, forKey: .displayName)
        capturesHistory = try container.decodeIfPresent(Bool.self, forKey: .capturesHistory) ?? true
        allowsOCR = try container.decodeIfPresent(Bool.self, forKey: .allowsOCR) ?? true
        allowsTextExpansion = try container.decodeIfPresent(Bool.self, forKey: .allowsTextExpansion) ?? true
        allowsShelfShortcut = try container.decodeIfPresent(Bool.self, forKey: .allowsShelfShortcut) ?? true
        pasteMode = try container.decodeIfPresent(ClipboardAppPasteMode.self, forKey: .pasteMode) ?? .inherit
        smartPasteDefaultFormat = try container.decodeIfPresent(SmartPasteFormat.self, forKey: .smartPasteDefaultFormat) ?? .automatic
        allowsSmartPaste = try container.decodeIfPresent(Bool.self, forKey: .allowsSmartPaste) ?? true
        allowsSmartPasteLocalModel = try container.decodeIfPresent(Bool.self, forKey: .allowsSmartPasteLocalModel) ?? false
        smartPasteAlwaysShowsPreview = try container.decodeIfPresent(Bool.self, forKey: .smartPasteAlwaysShowsPreview) ?? true
        neverProcessesSmartPaste = try container.decodeIfPresent(Bool.self, forKey: .neverProcessesSmartPaste) ?? false
    }

    func matches(bundleIdentifier candidate: String) -> Bool {
        let candidate = candidate.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let identifier = bundleIdentifier.lowercased()
        return candidate == identifier || candidate.hasPrefix(identifier + ".")
    }

    func normalized() -> ClipboardAppRule? {
        let identifier = bundleIdentifier
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
        guard !identifier.isEmpty,
              identifier.count <= 255,
              identifier.rangeOfCharacter(from: .whitespacesAndNewlines) == nil
        else { return nil }

        let cleanedName = displayName.trimmingCharacters(in: .whitespacesAndNewlines)
        var value = self
        value.bundleIdentifier = identifier
        value.displayName = String((cleanedName.isEmpty ? identifier : cleanedName).prefix(100))
        return value
    }
}
