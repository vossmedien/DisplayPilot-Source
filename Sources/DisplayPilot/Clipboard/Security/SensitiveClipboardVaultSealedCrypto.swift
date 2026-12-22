import CryptoKit
import Foundation

struct SensitiveClipboardVaultSealedFile: Codable, Sendable {
    let version: Int
    var records: [SensitiveClipboardVaultSealedRecord]
    /// Records this Mac dropped by itself, never ones the user deleted. Sync must
    /// not turn them into deletions. Identifiers only; absent in older files.
    var evictedIDs: [String]?

    static let maximumEvictedIDs = 2_000

    init(records: [SensitiveClipboardVaultSealedRecord] = []) {
        version = 2
        self.records = records
    }

    mutating func noteEvictions(_ ids: [String]) {
        guard !ids.isEmpty else { return }
        let added = Set(ids)
        let kept = (evictedIDs ?? []).filter { !added.contains($0) }
        evictedIDs = Array((kept + ids).suffix(Self.maximumEvictedIDs))
    }
}

struct SensitiveClipboardVaultSealedRecord: Codable, Sendable {
    let id: String
    let createdAt: Date
    let ephemeralPublicKeyDER: Data
    let combinedCiphertext: Data
    /// Kept outside the ciphertext so automatic capture can decide what it may
    /// evict without asking for authentication. It names only the origin.
    var origin: String?
}

private struct SensitiveClipboardVaultSealedPayload: Codable {
    let text: String
    let title: String
    let customName: ClipboardItemName?
    let sourceExtensionID: String
    let sourceWebURL: String?
}

enum SensitiveClipboardVaultSealedCrypto {
    static func seal(
        _ record: SensitiveClipboardVaultRecord,
        publicKeyDER: Data
    ) throws -> SensitiveClipboardVaultSealedRecord {
        let recipient = try P256.KeyAgreement.PublicKey(derRepresentation: publicKeyDER)
        let ephemeral = P256.KeyAgreement.PrivateKey()
        let shared = try ephemeral.sharedSecretFromKeyAgreement(with: recipient)
        let key = derivedKey(shared: shared, recordID: record.id)
        let encoder = PropertyListEncoder()
        encoder.outputFormat = .binary
        let plaintext = try encoder.encode(SensitiveClipboardVaultSealedPayload(
            text: record.text,
            title: record.title,
            customName: record.customName,
            sourceExtensionID: record.sourceExtensionID,
            sourceWebURL: record.sourceWebURL
        ))
        let origin = record.origin.rawValue
        let box = try AES.GCM.seal(
            plaintext,
            using: key,
            authenticating: authenticatedContext(
                id: record.id,
                createdAt: record.createdAt,
                origin: origin
            )
        )
        guard let combined = box.combined else { throw SensitiveClipboardVaultError.invalidData }
        return SensitiveClipboardVaultSealedRecord(
            id: record.id,
            createdAt: record.createdAt,
            ephemeralPublicKeyDER: ephemeral.publicKey.derRepresentation,
            combinedCiphertext: combined,
            origin: origin
        )
    }

    static func open(
        _ envelope: SensitiveClipboardVaultSealedRecord,
        privateKeyData: Data
    ) throws -> SensitiveClipboardVaultRecord {
        let local = try P256.KeyAgreement.PrivateKey(rawRepresentation: privateKeyData)
        let ephemeral = try P256.KeyAgreement.PublicKey(derRepresentation: envelope.ephemeralPublicKeyDER)
        let shared = try local.sharedSecretFromKeyAgreement(with: ephemeral)
        let key = derivedKey(shared: shared, recordID: envelope.id)
        let box = try AES.GCM.SealedBox(combined: envelope.combinedCiphertext)
        let plaintext = try AES.GCM.open(
            box,
            using: key,
            authenticating: authenticatedContext(
                id: envelope.id,
                createdAt: envelope.createdAt,
                origin: envelope.origin
            )
        )
        let payload = try PropertyListDecoder().decode(SensitiveClipboardVaultSealedPayload.self, from: plaintext)
        return SensitiveClipboardVaultRecord(
            id: envelope.id,
            text: payload.text,
            title: payload.title,
            customName: payload.customName,
            sourceExtensionID: payload.sourceExtensionID,
            sourceWebURL: payload.sourceWebURL,
            createdAt: envelope.createdAt,
            origin: envelope.origin.flatMap(SensitiveClipboardVaultRecord.Origin.init(rawValue:))
                ?? .automatic
        )
    }

    private static func derivedKey(shared: SharedSecret, recordID: String) -> SymmetricKey {
        shared.hkdfDerivedSymmetricKey(
            using: SHA256.self,
            salt: Data(recordID.utf8),
            sharedInfo: Data("DisplayPilot.SensitiveVault.Record.v2".utf8),
            outputByteCount: 32
        )
    }

    /// Only a user-saved record extends the authenticated context. Automatically
    /// captured records keep the historical bytes, so an older version can still
    /// read them after a rollback; it reports user-saved envelopes as damaged
    /// instead. Changing a marker cannot pass the tag either way.
    static func authenticatedContext(id: String, createdAt: Date, origin: String?) -> Data {
        var data = Data("DisplayPilot.SensitiveVault.Record.v2|".utf8)
        data.append(Data(id.utf8))
        var timestamp = createdAt.timeIntervalSince1970.bitPattern.bigEndian
        withUnsafeBytes(of: &timestamp) { data.append(contentsOf: $0) }
        if origin == SensitiveClipboardVaultRecord.Origin.userSaved.rawValue {
            data.append(Data("|userSaved".utf8))
        }
        return data
    }
}
