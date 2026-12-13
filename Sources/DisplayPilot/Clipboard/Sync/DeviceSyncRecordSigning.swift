import CryptoKit
import Foundation

enum DeviceSyncRecordSigning {
    static func sign(_ record: ClipboardEncryptedSyncRecord, privateKey: Data) throws -> Data {
        let key = try P256.Signing.PrivateKey(rawRepresentation: privateKey)
        return try key.signature(for: canonicalData(record)).derRepresentation
    }

    static func verify(
        _ record: ClipboardEncryptedSyncRecord,
        signature: Data,
        publicKeyDER: Data
    ) -> Bool {
        guard let key = try? P256.Signing.PublicKey(derRepresentation: publicKeyDER),
              let value = try? P256.Signing.ECDSASignature(derRepresentation: signature)
        else { return false }
        return key.isValidSignature(value, for: canonicalData(record))
    }

    static func canonicalData(_ record: ClipboardEncryptedSyncRecord) -> Data {
        let seconds = Int64(record.modifiedAt.timeIntervalSince1970.rounded(.down))
        let digest = Data(SHA256.hash(data: record.encryptedPayload)).base64URLEncodedString()
        return Data([
            "DisplayPilot.RecordSignature.v1",
            String(record.version),
            record.recordName,
            record.entityKind.rawValue,
            String(seconds),
            String(record.logicalClock),
            record.originDeviceTag,
            record.isDeleted ? "1" : "0",
            String(record.keyEpoch),
            digest
        ].joined(separator: "\n").utf8)
    }
}
