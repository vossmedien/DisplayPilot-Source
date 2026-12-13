import CryptoKit
import Foundation

actor EncryptedClipboardBlobStore: ClipboardBlobStoring {
    private let directory: URL
    private let crypto: any ClipboardCryptographic
    private let fileManager: FileManager
    private let maximumBlobBytes: Int

    init(
        directory: URL,
        crypto: any ClipboardCryptographic,
        fileManager: FileManager = .default,
        maximumBlobBytes: Int = 250 * 1_024 * 1_024
    ) {
        self.directory = directory
        self.crypto = crypto
        self.fileManager = fileManager
        self.maximumBlobBytes = maximumBlobBytes
    }

    func write(_ data: Data, identifier: String, authenticatedContext: Data) async throws -> ClipboardBlobReference {
        guard data.count <= maximumBlobBytes else { throw ClipboardBlobStoreError.oversized }
        try prepareDirectory()
        let encrypted = try await crypto.seal(data, purpose: .blob, authenticatedContext: authenticatedContext)
        let url = fileURL(for: identifier)
        try encrypted.write(to: url, options: [.atomic])
        try fileManager.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
        return ClipboardBlobReference(identifier: identifier, encryptedByteCount: Int64(encrypted.count))
    }

    func read(_ reference: ClipboardBlobReference, authenticatedContext: Data) async throws -> Data {
        let data = try Data(contentsOf: fileURL(for: reference.identifier), options: [.mappedIfSafe])
        return try await crypto.open(data, purpose: .blob, authenticatedContext: authenticatedContext)
    }

    func delete(_ reference: ClipboardBlobReference) throws {
        let url = fileURL(for: reference.identifier)
        if fileManager.fileExists(atPath: url.path) { try fileManager.removeItem(at: url) }
    }

    func removeAll() throws {
        if fileManager.fileExists(atPath: directory.path) { try fileManager.removeItem(at: directory) }
    }

    func storedByteCount() throws -> Int64 {
        guard let enumerator = fileManager.enumerator(
            at: directory,
            includingPropertiesForKeys: [.fileSizeKey, .isRegularFileKey],
            options: [.skipsHiddenFiles]
        ) else { return 0 }
        var total: Int64 = 0
        for case let url as URL in enumerator {
            let values = try url.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey])
            if values.isRegularFile == true { total += Int64(values.fileSize ?? 0) }
        }
        return total
    }

    private func prepareDirectory() throws {
        try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
        try fileManager.setAttributes([.posixPermissions: 0o700], ofItemAtPath: directory.path)
    }

    private func fileURL(for identifier: String) -> URL {
        let digest = SHA256.hash(data: Data(identifier.utf8)).map { String(format: "%02x", $0) }.joined()
        return directory.appendingPathComponent("\(digest).clipblob", isDirectory: false)
    }
}

enum ClipboardBlobStoreError: LocalizedError {
    case oversized

    var errorDescription: String? { "Der Clipboard-Inhalt überschreitet die zulässige Blob-Größe." }
}
