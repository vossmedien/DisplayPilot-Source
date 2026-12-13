import CloudKit
import Foundation

struct CloudKitClipboardRecordCodec: Sendable {
    static let recordType = "EncryptedClipboardRecord"
    static let inlinePayloadLimit = 700 * 1_024

    func encode(
        _ upload: ClipboardCloudUpload,
        zoneID: CKRecordZone.ID,
        assetDirectory: URL
    ) throws -> CloudKitEncodedClipboardRecord {
        let source = upload.record
        guard source.keyEpoch == 1, source.recordSignature == nil else {
            throw ClipboardCloudSyncError.invalidRecord
        }
        let recordID = CKRecord.ID(recordName: source.recordName, zoneID: zoneID)
        let record: CKRecord
        if let systemFields = upload.transportMetadata {
            record = try decodeSystemFields(systemFields, expectedRecordID: recordID)
        } else {
            record = CKRecord(recordType: Self.recordType, recordID: recordID)
        }
        record[Field.schemaVersion] = NSNumber(value: source.version)
        record[Field.entityKind] = source.entityKind.rawValue as NSString
        record[Field.modifiedAt] = source.modifiedAt as NSDate
        record[Field.logicalClock] = NSNumber(value: source.logicalClock)
        record[Field.originDeviceTag] = source.originDeviceTag as NSString
        record[Field.isDeleted] = NSNumber(value: source.isDeleted)
        record[Field.payload] = nil
        record[Field.payloadAsset] = nil

        guard source.encryptedPayload.count > Self.inlinePayloadLimit else {
            record[Field.payload] = source.encryptedPayload as NSData
            return CloudKitEncodedClipboardRecord(record: record, temporaryAssetURL: nil)
        }
        try FileManager.default.createDirectory(at: assetDirectory, withIntermediateDirectories: true)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: assetDirectory.path)
        let assetURL = assetDirectory.appendingPathComponent("\(source.recordName)-\(UUID().uuidString).asset")
        try source.encryptedPayload.write(to: assetURL, options: [.atomic, .completeFileProtection])
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: assetURL.path)
        record[Field.payloadAsset] = CKAsset(fileURL: assetURL)
        return CloudKitEncodedClipboardRecord(record: record, temporaryAssetURL: assetURL)
    }

    func decode(_ record: CKRecord) throws -> ClipboardCloudPulledRecord {
        guard record.recordType == Self.recordType,
              let version = (record[Field.schemaVersion] as? NSNumber)?.intValue,
              let kindValue = record[Field.entityKind] as? String,
              let kind = ClipboardSyncEntityKind(rawValue: kindValue),
              let modifiedAt = record[Field.modifiedAt] as? Date,
              let logicalClock = (record[Field.logicalClock] as? NSNumber)?.int64Value,
              let originDeviceTag = record[Field.originDeviceTag] as? String,
              let isDeleted = (record[Field.isDeleted] as? NSNumber)?.boolValue,
              let payload = try encryptedPayload(from: record)
        else { throw ClipboardCloudSyncError.invalidRecord }
        let encrypted = ClipboardEncryptedSyncRecord(
            version: version,
            recordName: record.recordID.recordName,
            entityKind: kind,
            modifiedAt: modifiedAt,
            logicalClock: logicalClock,
            originDeviceTag: originDeviceTag,
            isDeleted: isDeleted,
            encryptedPayload: payload,
            keyEpoch: 1,
            recordSignature: nil
        )
        return ClipboardCloudPulledRecord(
            record: encrypted,
            transportRevision: record.recordChangeTag,
            transportMetadata: try encodeSystemFields(record)
        )
    }

    func pushResult(from record: CKRecord) throws -> ClipboardCloudPushResult {
        ClipboardCloudPushResult(
            recordName: record.recordID.recordName,
            transportRevision: record.recordChangeTag,
            transportMetadata: try encodeSystemFields(record)
        )
    }

    private func encryptedPayload(from record: CKRecord) throws -> Data? {
        if let data = record[Field.payload] as? Data { return data }
        if let asset = record[Field.payloadAsset] as? CKAsset,
           let fileURL = asset.fileURL {
            return try Data(contentsOf: fileURL, options: [.mappedIfSafe])
        }
        return nil
    }

    private func encodeSystemFields(_ record: CKRecord) throws -> Data {
        let archiver = NSKeyedArchiver(requiringSecureCoding: true)
        record.encodeSystemFields(with: archiver)
        archiver.finishEncoding()
        return archiver.encodedData
    }

    private func decodeSystemFields(_ data: Data, expectedRecordID: CKRecord.ID) throws -> CKRecord {
        let unarchiver: NSKeyedUnarchiver
        do {
            unarchiver = try NSKeyedUnarchiver(forReadingFrom: data)
        } catch {
            throw ClipboardCloudSyncError.invalidRecord
        }
        defer { unarchiver.finishDecoding() }
        unarchiver.requiresSecureCoding = true
        guard let record = CKRecord(coder: unarchiver), record.recordID == expectedRecordID else {
            throw ClipboardCloudSyncError.invalidRecord
        }
        return record
    }
}

struct CloudKitEncodedClipboardRecord: @unchecked Sendable {
    var record: CKRecord
    var temporaryAssetURL: URL?
}

private enum Field {
    static let schemaVersion = "schemaVersion"
    static let entityKind = "entityKind"
    static let modifiedAt = "modifiedAt"
    static let logicalClock = "logicalClock"
    static let originDeviceTag = "originDeviceTag"
    static let isDeleted = "isDeleted"
    static let payload = "encryptedPayload"
    static let payloadAsset = "encryptedPayloadAsset"
}
