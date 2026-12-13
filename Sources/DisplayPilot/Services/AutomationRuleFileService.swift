import AppKit
import Foundation
import UniformTypeIdentifiers

struct AutomationRuleExportDocument: Codable, Equatable, Sendable {
    static let currentVersion = 1

    var version: Int
    var exportedAt: Date
    var rules: [AutomationRule]

    init(
        version: Int = currentVersion,
        exportedAt: Date = Date(),
        rules: [AutomationRule]
    ) {
        self.version = version
        self.exportedAt = exportedAt
        self.rules = rules
    }
}

enum AutomationRuleFileError: LocalizedError, Equatable {
    case invalidDocument
    case unsupportedVersion(Int)

    var errorDescription: String? {
        switch self {
        case .invalidDocument:
            L10n.string(
                "automation.import.invalidFile",
                "Die Datei ist kein gültiger DisplayPilot-Automation-Export."
            )
        case .unsupportedVersion(let version):
            L10n.format(
                "automation.import.unsupportedVersion",
                "Diese Automation-Datei verwendet Version %d. Diese DisplayPilot-Version unterstützt nur Version %d.",
                version,
                AutomationRuleExportDocument.currentVersion
            )
        }
    }
}

struct AutomationRuleFileService: Sendable {
    private let encoder: JSONEncoder
    private let decoder: JSONDecoder

    init() {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601

        self.encoder = encoder
        self.decoder = decoder
    }

    func export(_ rules: [AutomationRule], to url: URL) throws {
        let document = AutomationRuleExportDocument(rules: rules)
        let data = try encoder.encode(document)
        try data.write(to: url, options: [.atomic])
    }

    func importRules(from url: URL) throws -> [AutomationRule] {
        let data = try Data(contentsOf: url)
        if let document = try? decoder.decode(AutomationRuleExportDocument.self, from: data) {
            guard document.version <= AutomationRuleExportDocument.currentVersion else {
                throw AutomationRuleFileError.unsupportedVersion(document.version)
            }

            return document.rules
        }

        if let rules = try? decoder.decode([AutomationRule].self, from: data) {
            return rules
        }

        throw AutomationRuleFileError.invalidDocument
    }
}

@MainActor
struct AutomationRulePanelService {
    func exportURL() -> URL? {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = "DisplayPilot-Automations.json"
        panel.canCreateDirectories = true

        guard panel.runModal() == .OK else {
            return nil
        }

        return panel.url
    }

    func importURL() -> URL? {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false

        guard panel.runModal() == .OK else {
            return nil
        }

        return panel.url
    }
}
