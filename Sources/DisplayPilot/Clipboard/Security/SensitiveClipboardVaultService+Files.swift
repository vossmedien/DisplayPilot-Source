import CryptoKit
import Foundation

extension SensitiveClipboardVaultService {
    var legacyAuthenticatedContext: Data { Data("DisplayPilot.SensitiveVault.v1".utf8) }

    func openLegacy(using key: SymmetricKey) throws -> [SensitiveClipboardVaultRecord] {
        guard let data = try vaultData(at: vaultURL()) else { return [] }
        let envelope = try decoder.decode(LegacyEnvelope.self, from: data)
        guard envelope.version == 1 else { throw SensitiveClipboardVaultError.invalidData }
        let box = try AES.GCM.SealedBox(combined: envelope.combinedCiphertext)
        let plaintext = try AES.GCM.open(box, using: key, authenticating: legacyAuthenticatedContext)
        return Array(try decoder.decode([SensitiveClipboardVaultRecord].self, from: plaintext)
            .prefix(Self.maximumRecords))
    }

    func sealedFile() throws -> SensitiveClipboardVaultSealedFile {
        guard let data = try vaultData(at: sealedVaultURL()) else {
            return SensitiveClipboardVaultSealedFile()
        }
        let file = try decoder.decode(SensitiveClipboardVaultSealedFile.self, from: data)
        guard file.version == 2, file.records.count <= Self.maximumRecords else {
            throw SensitiveClipboardVaultError.invalidData
        }
        return file
    }

    func writeLegacy(_ records: [SensitiveClipboardVaultRecord], using key: SymmetricKey) throws {
        let plaintext = try encoder.encode(records)
        let box = try AES.GCM.seal(plaintext, using: key, authenticating: legacyAuthenticatedContext)
        guard let combined = box.combined else { throw SensitiveClipboardVaultError.invalidData }
        try write(try encoder.encode(LegacyEnvelope(version: 1, combinedCiphertext: combined)), to: vaultURL())
    }

    func writeSealed(_ file: SensitiveClipboardVaultSealedFile) throws {
        try write(try encoder.encode(file), to: sealedVaultURL())
    }

    func write(_ data: Data, to url: URL) throws {
        guard data.count <= Self.maximumFileBytes else { throw SensitiveClipboardVaultError.storageLimit }
        try Task.checkCancellation()
        try prepareDirectory(for: url)
        try Task.checkCancellation()
        try fileOperations.write(data, url)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
    }

    func vaultData(at url: URL) throws -> Data? {
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        let data = try Data(contentsOf: url, options: [.mappedIfSafe])
        guard data.count <= Self.maximumFileBytes else {
            throw SensitiveClipboardVaultError.storageLimit
        }
        return data.isEmpty ? nil : data
    }

    func hasStoredData(at url: URL) throws -> Bool {
        try vaultData(at: url) != nil
    }

    func prepareDirectory(for url: URL) throws {
        let directory = url.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: directory.path)
    }

    func vaultURL() throws -> URL {
        if let vaultURLOverride { return vaultURLOverride }
        return try defaultDirectory().appendingPathComponent("vault.bin")
    }

    func sealedVaultURL() throws -> URL {
        if let sealedVaultURLOverride { return sealedVaultURLOverride }
        if let vaultURLOverride {
            return vaultURLOverride.deletingPathExtension().appendingPathExtension("sealed.bin")
        }
        return try defaultDirectory().appendingPathComponent("sealed-vault.bin")
    }

    private func defaultDirectory() throws -> URL {
        let base = try FileManager.default.url(
            for: .applicationSupportDirectory,
            in: .userDomainMask,
            appropriateFor: nil,
            create: true
        )
        return base.appendingPathComponent("DisplayPilot/SensitiveVault", isDirectory: true)
    }
}
