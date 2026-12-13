import Foundation

actor ClipboardLibraryArchiveFileService: ClipboardLibraryArchiving {
    private let crypto: any ClipboardCryptographic
    private let fileManager: FileManager

    init(
        crypto: any ClipboardCryptographic = ClipboardCryptoService(),
        fileManager: FileManager = .default
    ) {
        self.crypto = crypto
        self.fileManager = fileManager
    }

    func exportArchive(_ archive: ClipboardLibraryArchive, to url: URL) async throws {
        guard archive.version == ClipboardLibraryArchive.currentVersion else {
            throw ClipboardLibraryError.unsupportedArchive(archive.version)
        }
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys]
        let plaintext = try encoder.encode(archive)
        let encrypted = try await crypto.seal(
            plaintext,
            purpose: .export,
            authenticatedContext: archiveContext(version: archive.version)
        )
        let envelope = ClipboardLibraryArchiveEnvelope(
            version: archive.version,
            encryptedPayload: encrypted
        )
        let fileData = try PropertyListEncoder().encode(envelope)
        try fileData.write(to: url, options: .atomic)
        try? fileManager.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
    }

    func importArchive(from url: URL) async throws -> ClipboardLibraryArchive {
        do {
            let fileData = try Data(contentsOf: url, options: [.mappedIfSafe])
            guard fileData.count <= 20 * 1_024 * 1_024 else { throw ClipboardLibraryError.invalidArchive }
            let envelope = try PropertyListDecoder().decode(ClipboardLibraryArchiveEnvelope.self, from: fileData)
            guard envelope.version == ClipboardLibraryArchive.currentVersion else {
                throw ClipboardLibraryError.unsupportedArchive(envelope.version)
            }
            let plaintext = try await crypto.open(
                envelope.encryptedPayload,
                purpose: .export,
                authenticatedContext: archiveContext(version: envelope.version)
            )
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            let archive = try decoder.decode(ClipboardLibraryArchive.self, from: plaintext)
            guard archive.version == envelope.version else { throw ClipboardLibraryError.invalidArchive }
            return archive
        } catch let error as ClipboardLibraryError {
            throw error
        } catch {
            throw ClipboardLibraryError.invalidArchive
        }
    }

    private func archiveContext(version: Int) -> Data {
        Data("DisplayPilot|clipboard-library-export|v\(version)".utf8)
    }
}

private struct ClipboardLibraryArchiveEnvelope: Codable {
    var version: Int
    var encryptedPayload: Data
}
