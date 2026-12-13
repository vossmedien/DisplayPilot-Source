import Foundation
import OSLog

struct InputEventDiagnosticsPersistence: Sendable {
    static let currentFilename = "current-input-session.json"
    static let previousFilename = "previous-input-session.json"
    private static let logger = Logger(subsystem: "de.vossmedien.DisplayPilot", category: "InputDiagnostics")
    let directory: URL

    static func defaultDirectory(profile: DistributionProfile = .current) -> URL? {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?
            .appendingPathComponent(profile.bundleIdentifier, isDirectory: true)
            .appendingPathComponent("Diagnostics", isDirectory: true)
    }

    func startSession(_ snapshot: InputEventDiagnosticsSnapshot) {
        do {
            try prepareDirectory()
            let currentURL = directory.appendingPathComponent(Self.currentFilename)
            if FileManager.default.fileExists(atPath: currentURL.path) {
                let metadata = try currentURL.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey])
                if metadata.isRegularFile == true, metadata.isSymbolicLink != true,
                   let size = metadata.fileSize, size <= 65_536,
                   let previous = try? JSONDecoder.inputDiagnostics.decode(
                    InputEventDiagnosticsSnapshot.self, from: Data(contentsOf: currentURL)
                   ), previous.schemaVersion == 1 {
                    try save(previous, filename: Self.previousFilename)
                }
            }
            try save(snapshot, filename: Self.currentFilename)
        } catch { Self.logger.error("Could not initialize local input diagnostics") }
    }

    func write(_ snapshot: InputEventDiagnosticsSnapshot) {
        do {
            try prepareDirectory()
            try save(snapshot, filename: Self.currentFilename)
        } catch { Self.logger.error("Could not save local input diagnostics") }
    }

    private func prepareDirectory() throws {
        guard directory.isFileURL else { throw CocoaError(.fileWriteUnsupportedScheme) }
        try FileManager.default.createDirectory(
            at: directory, withIntermediateDirectories: true,
            attributes: [.posixPermissions: 0o700]
        )
        guard try directory.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink != true else {
            throw CocoaError(.fileWriteNoPermission)
        }
    }

    private func save(_ snapshot: InputEventDiagnosticsSnapshot, filename: String) throws {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(snapshot)
        guard data.count <= 65_536 else { throw CocoaError(.fileWriteOutOfSpace) }
        let url = directory.appendingPathComponent(filename)
        try data.write(to: url, options: .atomic)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
    }
}

private extension JSONDecoder {
    static var inputDiagnostics: JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }
}
