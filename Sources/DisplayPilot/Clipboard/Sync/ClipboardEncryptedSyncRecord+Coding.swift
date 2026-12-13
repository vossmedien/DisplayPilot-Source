import Foundation

extension ClipboardEncryptedSyncRecord {
    private enum CodingKeys: String, CodingKey {
        case version
        case recordName
        case entityKind
        case modifiedAt
        case logicalClock
        case originDeviceTag
        case isDeleted
        case encryptedPayload
        case keyEpoch
        case recordSignature
    }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        version = try values.decode(Int.self, forKey: .version)
        recordName = try values.decode(String.self, forKey: .recordName)
        entityKind = try values.decode(ClipboardSyncEntityKind.self, forKey: .entityKind)
        modifiedAt = try values.decode(Date.self, forKey: .modifiedAt)
        logicalClock = try values.decode(Int64.self, forKey: .logicalClock)
        originDeviceTag = try values.decode(String.self, forKey: .originDeviceTag)
        isDeleted = try values.decode(Bool.self, forKey: .isDeleted)
        encryptedPayload = try values.decode(Data.self, forKey: .encryptedPayload)
        keyEpoch = try values.decodeIfPresent(Int.self, forKey: .keyEpoch) ?? 1
        recordSignature = try values.decodeIfPresent(Data.self, forKey: .recordSignature)
    }

    func encode(to encoder: Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encode(version, forKey: .version)
        try values.encode(recordName, forKey: .recordName)
        try values.encode(entityKind, forKey: .entityKind)
        try values.encode(modifiedAt, forKey: .modifiedAt)
        try values.encode(logicalClock, forKey: .logicalClock)
        try values.encode(originDeviceTag, forKey: .originDeviceTag)
        try values.encode(isDeleted, forKey: .isDeleted)
        try values.encode(encryptedPayload, forKey: .encryptedPayload)
        try values.encode(keyEpoch, forKey: .keyEpoch)
        try values.encodeIfPresent(recordSignature, forKey: .recordSignature)
    }
}
