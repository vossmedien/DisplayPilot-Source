import Foundation

struct DeviceSyncCreateGroupRequest: Codable, Sendable {
    var groupIdentifier: String
    var deviceIdentifier: String
    var deviceCredentialHash: String
    var recoveryCredentialHash: String
    var signingPublicKeyDER: Data
    var agreementPublicKeyDER: Data
    var encryptedAlias: Data
    var appVersion: String
}

struct DeviceSyncCreateGroupResponse: Codable, Sendable {
    var groupIdentifier: String
    var keyEpoch: Int
}

struct DeviceSyncStartPairingRequest: Codable, Sendable {
    var pairingSecretHash: String
}

struct DeviceSyncStartPairingResponse: Codable, Sendable {
    var sessionIdentifier: String
    var expiresAt: Date
}

struct DeviceSyncPairingLookupRequest: Codable, Sendable {
    var sessionIdentifier: String
    var pairingSecret: String
}

struct DeviceSyncPairingLookupResponse: Codable, Sendable {
    var groupIdentifier: String
    var inviterAgreementPublicKeyDER: Data
    var keyEpoch: Int
    var expiresAt: Date
}

struct DeviceSyncJoinPairingRequest: Codable, Sendable {
    var sessionIdentifier: String
    var pairingSecret: String
    var joinReceiptHash: String
    var proposedDeviceIdentifier: String
    var proposedDeviceCredentialHash: String
    var signingPublicKeyDER: Data
    var agreementPublicKeyDER: Data
    var encryptedAlias: Data
    var proof: Data
    var safetyFingerprint: String
    var appVersion: String
}

struct DeviceSyncPairingStatusRequest: Codable, Sendable {
    var sessionIdentifier: String
    var joinReceipt: String
}

struct DeviceSyncPairingStatusResponse: Codable, Sendable {
    enum Status: String, Codable, Sendable { case pending, approved }
    var status: Status
    var groupIdentifier: String?
    var keyEpoch: Int?
    var keyEnvelope: DeviceSyncKeyEnvelope?
}

struct DeviceSyncPairingPollRequest: Codable, Sendable {
    var sessionIdentifier: String
}

struct DeviceSyncPairingPollResponse: Codable, Sendable {
    var request: DeviceSyncPairingRequest?
    var expiresAt: Date
}

struct DeviceSyncPairingApprovalRequest: Codable, Sendable {
    var sessionIdentifier: String
    var proposedDeviceIdentifier: String
    var keyEnvelope: DeviceSyncKeyEnvelope
    var encryptedAlias: Data
}

struct DeviceSyncRecoveryJoinRequest: Codable, Sendable {
    var groupIdentifier: String
    var recoveryCredential: String
    var deviceIdentifier: String
    var deviceCredentialHash: String
    var signingPublicKeyDER: Data
    var agreementPublicKeyDER: Data
    var encryptedAlias: Data
    var appVersion: String
    var keyEpoch: Int
}

struct DeviceSyncListMembersResponse: Codable, Sendable {
    var members: [DeviceSyncMember]
    var keyEpoch: Int
}

struct DeviceSyncRenameRequest: Codable, Sendable {
    var encryptedAlias: Data
}

struct DeviceSyncMemberEnvelope: Codable, Sendable {
    var deviceIdentifier: String
    var envelope: DeviceSyncKeyEnvelope
}

struct DeviceSyncRevokeRequest: Codable, Sendable {
    var deviceIdentifier: String
    var nextKeyEpoch: Int
    var nextRecoveryCredentialHash: String
    var envelopes: [DeviceSyncMemberEnvelope]
}

struct DeviceSyncEnvelopeResponse: Codable, Sendable {
    var keyEpoch: Int
    var envelope: DeviceSyncKeyEnvelope?
}

struct DeviceSyncRelayRecord: Codable, Equatable, Sendable {
    var record: ClipboardEncryptedSyncRecord
    var signerDeviceIdentifier: String
    var signingPublicKeyDER: Data
    var revision: Int64?
}

struct DeviceSyncPushRequest: Codable, Sendable {
    var idempotencyKey: String
    var records: [DeviceSyncRelayRecord]
}

struct DeviceSyncPushResponse: Codable, Sendable {
    struct Result: Codable, Sendable {
        var recordName: String
        var revision: Int64
    }
    var results: [Result]
}

enum DeviceSyncRecordChannel: String, Codable, Sendable {
    case library
    case protectedVault
}

struct DeviceSyncPullRequest: Codable, Sendable {
    var cursor: Int64
    var limit: Int
    var channel: DeviceSyncRecordChannel

    init(cursor: Int64, limit: Int, channel: DeviceSyncRecordChannel = .library) {
        self.cursor = cursor
        self.limit = limit
        self.channel = channel
    }

    private enum CodingKeys: String, CodingKey { case cursor, limit, channel }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        cursor = try values.decode(Int64.self, forKey: .cursor)
        limit = try values.decode(Int.self, forKey: .limit)
        channel = try values.decodeIfPresent(DeviceSyncRecordChannel.self, forKey: .channel) ?? .library
    }
}

struct DeviceSyncPullResponse: Codable, Sendable {
    var records: [DeviceSyncRelayRecord]
    var cursor: Int64
    var hasMore: Bool
    var unreadableRecordCount = 0

    private enum CodingKeys: String, CodingKey { case records, cursor, hasMore }
}

extension DeviceSyncPullResponse {
    /// One record of an unknown kind must not fail the whole page.
    private struct Element: Decodable {
        var record: DeviceSyncRelayRecord?

        init(from decoder: Decoder) throws {
            record = try? DeviceSyncRelayRecord(from: decoder)
        }
    }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        let elements = try values.decode([Element].self, forKey: .records)
        records = elements.compactMap(\.record)
        unreadableRecordCount = elements.count - records.count
        cursor = try values.decode(Int64.self, forKey: .cursor)
        hasMore = try values.decode(Bool.self, forKey: .hasMore)
    }
}

struct DeviceSyncAcknowledgeRequest: Codable, Sendable {
    var cursor: Int64
    var channel: DeviceSyncRecordChannel

    init(cursor: Int64, channel: DeviceSyncRecordChannel = .library) {
        self.cursor = cursor
        self.channel = channel
    }

    private enum CodingKeys: String, CodingKey { case cursor, channel }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        cursor = try values.decode(Int64.self, forKey: .cursor)
        channel = try values.decodeIfPresent(DeviceSyncRecordChannel.self, forKey: .channel) ?? .library
    }
}

struct DeviceSyncEmptyResponse: Codable, Sendable {
    var ok: Bool
}
