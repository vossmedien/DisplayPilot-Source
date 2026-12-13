import AppKit
import Foundation
import UniformTypeIdentifiers

struct WindowLayoutExportDocument: Codable, Equatable, Sendable {
    static let currentVersion = 2

    var version: Int
    var exportedAt: Date
    var snapshots: [WindowLayoutSnapshot]

    init(
        version: Int = currentVersion,
        exportedAt: Date = Date(),
        snapshots: [WindowLayoutSnapshot]
    ) {
        self.version = version
        self.exportedAt = exportedAt
        self.snapshots = snapshots
    }
}

enum WindowLayoutFileError: LocalizedError, Equatable {
    case invalidDocument
    case unsupportedVersion(Int)

    var errorDescription: String? {
        switch self {
        case .invalidDocument:
            L10n.string(
                "windows.layout.import.invalidFile",
                "Die Datei ist kein gültiger DisplayPilot-Fensterlayout-Export."
            )
        case .unsupportedVersion(let version):
            L10n.format(
                "windows.layout.import.unsupportedVersion",
                "Diese Fensterlayout-Datei verwendet Version %d. Diese DisplayPilot-Version unterstützt nur Version %d.",
                version,
                WindowLayoutExportDocument.currentVersion
            )
        }
    }
}

struct WindowLayoutFileService: Sendable {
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

    func export(_ snapshots: [WindowLayoutSnapshot], to url: URL) throws {
        let document = WindowLayoutExportDocument(snapshots: snapshots)
        let data = try encoder.encode(document)
        try data.write(to: url, options: [.atomic])
    }

    func importSnapshots(from url: URL) throws -> [WindowLayoutSnapshot] {
        let data = try Data(contentsOf: url)
        if let document = try? decoder.decode(WindowLayoutExportDocument.self, from: data) {
            guard document.version <= WindowLayoutExportDocument.currentVersion else {
                throw WindowLayoutFileError.unsupportedVersion(document.version)
            }

            return document.snapshots
        }

        if let snapshots = try? decoder.decode([WindowLayoutSnapshot].self, from: data) {
            return snapshots
        }

        throw WindowLayoutFileError.invalidDocument
    }
}

@MainActor
struct WindowLayoutPanelService {
    func exportURL() -> URL? {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = "DisplayPilot-Window-Layouts.json"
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
