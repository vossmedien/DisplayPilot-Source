import CryptoKit
import Foundation
import Security
actor ClipboardSyncCryptoService: ClipboardSyncCryptographic {
    static let keyByteCount = 32
    static let checksumByteCount = 4
    let keyStore: any ClipboardKeyStoring
    let keyIdentifier: ClipboardKeyIdentifier
    let namingKeyIdentifier: ClipboardKeyIdentifier
    private let keyEpoch: Int
    let createsMissingKey: Bool
    private let encoder = PropertyListEncoder()
    private let decoder = PropertyListDecoder()
    var cachedMasterKey: SymmetricKey?
    var cachedNamingKey: SymmetricKey?
    private(set) var keyAccessEpoch: UInt64 = 0
    nonisolated let mutationSerializer = ClipboardSyncCryptoMutationSerializer()
    init(
        keyStore: any ClipboardKeyStoring = KeychainClipboardKeyStore(),
        keyIdentifier: ClipboardKeyIdentifier = .syncMaster,
        namingKeyIdentifier: ClipboardKeyIdentifier? = nil,
        keyEpoch: Int = 1,
        createsMissingKey: Bool = true
    ) {
        self.keyStore = keyStore
        self.keyIdentifier = keyIdentifier
        self.namingKeyIdentifier = namingKeyIdentifier ?? keyIdentifier
        self.keyEpoch = max(keyEpoch, 1)
        self.createsMissingKey = createsMissingKey
        encoder.outputFormat = .binary
    }
    func seal(_ payload: ClipboardSyncPayload) async throws -> ClipboardEncryptedSyncRecord {
        let accessEpoch = try beginKeyAccess()
        guard payload.version == ClipboardSyncPayload.currentVersion else {
            throw ClipboardSyncError.unsupportedPayloadVersion(payload.version)
        }
        // Device-sync records cross a JSON ISO-8601 boundary. Foundation's
        // `.iso8601` strategy intentionally serializes whole seconds, so using
        // an unrounded local `Date` in the authenticated header makes the same
        // record impossible to open after a relay round-trip. Normalize the
        // payload and its public header before sealing; the logical clock stays
        // the primary ordering key and preserves deterministic conflict
        // resolution for changes created within the same second.
        var normalizedPayload = payload
        normalizedPayload.syncVersion.modifiedAt = Self.transportStableDate(
            payload.syncVersion.modifiedAt
        )
        let recordName = try await recordName(
            entityKind: normalizedPayload.entityKind,
            entityIdentifier: normalizedPayload.entityIdentifier,
            accessEpoch: accessEpoch
        )
        let originTag = try await deviceTag(
            for: normalizedPayload.syncVersion.originDeviceIdentifier,
            accessEpoch: accessEpoch
        )
        let header = ClipboardEncryptedSyncRecord(
            recordName: recordName,
            entityKind: normalizedPayload.entityKind,
            modifiedAt: normalizedPayload.syncVersion.modifiedAt,
            logicalClock: normalizedPayload.syncVersion.logicalClock,
            originDeviceTag: originTag,
            isDeleted: normalizedPayload.isDeleted,
            encryptedPayload: Data(),
            keyEpoch: keyEpoch
        )
        let plaintext = try encoder.encode(normalizedPayload)
        let sealed = try AES.GCM.seal(
            plaintext,
            using: try await derivedKey(
                purpose: Self.encryptionPurpose(for: normalizedPayload.entityKind),
                accessEpoch: accessEpoch
            ),
            authenticating: authenticatedContext(for: header)
        )
        try validateKeyAccess(accessEpoch)
        guard let combined = sealed.combined else { throw ClipboardSyncError.invalidPayload }
        var result = header
        result.encryptedPayload = combined
        return result
    }
    func open(_ record: ClipboardEncryptedSyncRecord) async throws -> ClipboardSyncPayload {
        let accessEpoch = try beginKeyAccess()
        guard record.version == ClipboardEncryptedSyncRecord.currentVersion else {
            throw ClipboardSyncError.unsupportedPayloadVersion(record.version)
        }
        let box: AES.GCM.SealedBox
        do {
            box = try AES.GCM.SealedBox(combined: record.encryptedPayload)
        } catch {
            throw ClipboardSyncError.invalidPayload
        }
        let plaintext: Data
        let key = try await derivedKey(
            purpose: Self.encryptionPurpose(for: record.entityKind),
            accessEpoch: accessEpoch
        )
        do {
            plaintext = try AES.GCM.open(
                box,
                using: key,
                authenticating: authenticatedContext(for: record)
            )
        } catch {
            guard record.keyEpoch == 1,
                  let legacy = try? AES.GCM.open(
                    box,
                    using: key,
                    authenticating: authenticatedContext(for: record, includesEpoch: false)
                  )
            else { throw ClipboardSyncError.invalidPayload }
            plaintext = legacy
        }
        let payload: ClipboardSyncPayload
        do { payload = try decoder.decode(ClipboardSyncPayload.self, from: plaintext) }
        catch { throw ClipboardSyncError.invalidPayload }
        guard payload.version == ClipboardSyncPayload.currentVersion else {
            throw ClipboardSyncError.unsupportedPayloadVersion(payload.version)
        }
        let expectedName = try await recordName(
            entityKind: payload.entityKind,
            entityIdentifier: payload.entityIdentifier,
            accessEpoch: accessEpoch
        )
        let expectedTag = try await deviceTag(
            for: payload.syncVersion.originDeviceIdentifier,
            accessEpoch: accessEpoch
        )
        try validateKeyAccess(accessEpoch)
        guard expectedName == record.recordName,
              expectedTag == record.originDeviceTag,
              payload.entityKind == record.entityKind,
              payload.syncVersion.modifiedAt == record.modifiedAt,
              payload.syncVersion.logicalClock == record.logicalClock,
              payload.isDeleted == record.isDeleted
        else { throw ClipboardSyncError.metadataMismatch }
        return payload
    }

    private func authenticatedContext(
        for record: ClipboardEncryptedSyncRecord,
        includesEpoch: Bool = true
    ) -> Data {
        let modifiedBits = record.modifiedAt.timeIntervalSince1970.bitPattern
        let base = "sync|v:\(record.version)|name:\(record.recordName)|kind:\(record.entityKind.rawValue)"
            + "|modified:\(modifiedBits)|clock:\(record.logicalClock)|origin:\(record.originDeviceTag)|deleted:\(record.isDeleted)"
        return Data((includesEpoch ? "\(base)|epoch:\(record.keyEpoch)" : base).utf8)
    }

    private static func transportStableDate(_ date: Date) -> Date {
        Date(timeIntervalSince1970: date.timeIntervalSince1970.rounded(.down))
    }

    private static func encryptionPurpose(for kind: ClipboardSyncEntityKind) -> String {
        kind == .protectedVaultRecord ? "protected-vault-record-encryption" : "record-encryption"
    }

    func invalidateKeyAccess() -> UInt64 {
        keyAccessEpoch &+= 1
        cachedMasterKey = nil
        cachedNamingKey = nil
        return keyAccessEpoch
    }
}
