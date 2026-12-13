import AppKit
import Foundation
import UniformTypeIdentifiers

struct InputRoutingProfileExportDocument: Codable, Equatable, Sendable {
    static let currentVersion = 1

    var version: Int
    var exportedAt: Date
    var profiles: [InputRoutingProfile]

    init(
        version: Int = currentVersion,
        exportedAt: Date = Date(),
        profiles: [InputRoutingProfile]
    ) {
        self.version = version
        self.exportedAt = exportedAt
        self.profiles = profiles
    }
}

enum InputRoutingProfileFileError: LocalizedError, Equatable {
    case invalidDocument
    case unsupportedVersion(Int)

    var errorDescription: String? {
        switch self {
        case .invalidDocument:
            L10n.string(
                "input.profile.import.invalidFile",
                "Die Datei ist kein gültiger DisplayPilot-Input-Routing-Export."
            )
        case .unsupportedVersion(let version):
            L10n.format(
                "input.profile.import.unsupportedVersion",
                "Diese Input-Routing-Datei verwendet Version %d. Diese DisplayPilot-Version unterstützt nur Version %d.",
                version,
                InputRoutingProfileExportDocument.currentVersion
            )
        }
    }
}

struct InputRoutingProfileFileService: Sendable {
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

    func export(_ profiles: [InputRoutingProfile], to url: URL) throws {
        let document = InputRoutingProfileExportDocument(profiles: profiles)
        let data = try encoder.encode(document)
        try data.write(to: url, options: [.atomic])
    }

    func importProfiles(from url: URL) throws -> [InputRoutingProfile] {
        let data = try Data(contentsOf: url)
        if let document = try? decoder.decode(InputRoutingProfileExportDocument.self, from: data) {
            guard document.version <= InputRoutingProfileExportDocument.currentVersion else {
                throw InputRoutingProfileFileError.unsupportedVersion(document.version)
            }

            return document.profiles
        }

        if let profiles = try? decoder.decode([InputRoutingProfile].self, from: data) {
            return profiles
        }

        throw InputRoutingProfileFileError.invalidDocument
    }
}

@MainActor
struct InputRoutingProfilePanelService {
    func exportURL() -> URL? {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = "DisplayPilot-Input-Routing.json"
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
