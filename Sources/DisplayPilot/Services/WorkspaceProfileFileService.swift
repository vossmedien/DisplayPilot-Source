import Foundation

struct WorkspaceProfileExportDocument: Codable, Equatable, Sendable {
    static let currentVersion = 1

    var version: Int
    var exportedAt: Date
    var profiles: [WorkspaceProfile]

    init(
        version: Int = currentVersion,
        exportedAt: Date = Date(),
        profiles: [WorkspaceProfile]
    ) {
        self.version = version
        self.exportedAt = exportedAt
        self.profiles = profiles
    }
}

enum WorkspaceProfileFileError: LocalizedError, Equatable {
    case invalidDocument
    case unsupportedVersion(Int)

    var errorDescription: String? {
        switch self {
        case .invalidDocument:
            L10n.string(
                "workspace.import.invalidFile",
                "Die Datei ist kein gültiger DisplayPilot-Workspace-Export."
            )
        case .unsupportedVersion(let version):
            L10n.format(
                "workspace.import.unsupportedVersion",
                "Diese Workspace-Datei verwendet Version %d. Diese DisplayPilot-Version unterstützt nur Version %d.",
                version,
                WorkspaceProfileExportDocument.currentVersion
            )
        }
    }
}

struct WorkspaceProfileFileService: Sendable {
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

    func export(_ profiles: [WorkspaceProfile], to url: URL) throws {
        let document = WorkspaceProfileExportDocument(profiles: profiles)
        let data = try encoder.encode(document)
        try data.write(to: url, options: [.atomic])
    }

    func importProfiles(from url: URL) throws -> [WorkspaceProfile] {
        let data = try Data(contentsOf: url)
        if let document = try? decoder.decode(WorkspaceProfileExportDocument.self, from: data) {
            guard document.version <= WorkspaceProfileExportDocument.currentVersion else {
                throw WorkspaceProfileFileError.unsupportedVersion(document.version)
            }

            return document.profiles
        }

        if let profiles = try? decoder.decode([WorkspaceProfile].self, from: data) {
            return profiles
        }

        throw WorkspaceProfileFileError.invalidDocument
    }
}
