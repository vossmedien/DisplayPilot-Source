import Foundation

enum ClipboardSyncEntityKind: String, CaseIterable, Codable, Sendable {
    case collection
    case smartCollection
    case snippet
    case historyItem
    case protectedVaultRecord
    case device
    case handoff
}

struct ClipboardSyncVersion: Codable, Equatable, Sendable {
    var modifiedAt: Date
    var logicalClock: Int64
    var originDeviceIdentifier: String

    func isNewer(than other: ClipboardSyncVersion) -> Bool {
        if logicalClock != other.logicalClock { return logicalClock > other.logicalClock }
        if modifiedAt != other.modifiedAt { return modifiedAt > other.modifiedAt }
        return originDeviceIdentifier > other.originDeviceIdentifier
    }
}

struct ClipboardSyncPayload: Codable, Equatable, Sendable {
    static let currentVersion = 1

    var version: Int
    var entityKind: ClipboardSyncEntityKind
    var entityIdentifier: String
    var syncVersion: ClipboardSyncVersion
    var body: Data?
    var targetDeviceIdentifier: String?
    var expiresAt: Date?

    init(
        version: Int = currentVersion,
        entityKind: ClipboardSyncEntityKind,
        entityIdentifier: String,
        syncVersion: ClipboardSyncVersion,
        body: Data?,
        targetDeviceIdentifier: String? = nil,
        expiresAt: Date? = nil
    ) {
        self.version = version
        self.entityKind = entityKind
        self.entityIdentifier = entityIdentifier
        self.syncVersion = syncVersion
        self.body = body
        self.targetDeviceIdentifier = targetDeviceIdentifier
        self.expiresAt = expiresAt
    }

    var isDeleted: Bool { body == nil }
}

struct ClipboardEncryptedSyncRecord: Codable, Equatable, Sendable {
    static let currentVersion = 1

    var version: Int
    var recordName: String
    var entityKind: ClipboardSyncEntityKind
    var modifiedAt: Date
    var logicalClock: Int64
    var originDeviceTag: String
    var isDeleted: Bool
    var encryptedPayload: Data
    var keyEpoch: Int
    var recordSignature: Data?

    init(
        version: Int = currentVersion,
        recordName: String,
        entityKind: ClipboardSyncEntityKind,
        modifiedAt: Date,
        logicalClock: Int64,
        originDeviceTag: String,
        isDeleted: Bool,
        encryptedPayload: Data,
        keyEpoch: Int = 1,
        recordSignature: Data? = nil
    ) {
        self.version = version
        self.recordName = recordName
        self.entityKind = entityKind
        self.modifiedAt = modifiedAt
        self.logicalClock = logicalClock
        self.originDeviceTag = originDeviceTag
        self.isDeleted = isDeleted
        self.encryptedPayload = encryptedPayload
        self.keyEpoch = keyEpoch
        self.recordSignature = recordSignature
    }
}

struct ClipboardSyncDevice: Codable, Equatable, Identifiable, Sendable {
    var id: String
    var alias: String
    var lastSeenAt: Date
    var appVersion: String
}

struct ClipboardSyncHandoff: Codable, Equatable, Identifiable, Sendable {
    var id: String
    var targetDeviceIdentifier: String
    var item: ClipboardItem
    var createdAt: Date
    var expiresAt: Date
}

struct ClipboardPendingSyncChange: Equatable, Sendable {
    var queueIdentifiers: [Int64]
    var payload: ClipboardSyncPayload
}

struct ClipboardSyncLedgerEntry: Equatable, Sendable {
    var scope: ClipboardSyncScope = .iCloudPrivate
    var recordName: String
    var entityKind: ClipboardSyncEntityKind
    var entityIdentifier: String
    var localEntityIdentifier: String? = nil
    var syncVersion: ClipboardSyncVersion
    var isDeleted: Bool
    var transportRevision: String?
    var transportMetadata: Data? = nil
    var contentDigest: Data?
    var updatedAt: Date
}

struct ClipboardSyncUpload: Equatable, Sendable {
    var record: ClipboardEncryptedSyncRecord
    var transportMetadata: Data?
}

struct ClipboardSyncPushResult: Equatable, Sendable {
    var recordName: String
    var transportRevision: String?
    var transportMetadata: Data
}

struct ClipboardSyncPulledRecord: Equatable, Sendable {
    var record: ClipboardEncryptedSyncRecord
    var transportRevision: String?
    var transportMetadata: Data
}

struct ClipboardSyncPullBatch: Equatable, Sendable {
    var records: [ClipboardSyncPulledRecord]
    var externallyDeletedRecordNames: [String]
}

typealias ClipboardCloudUpload = ClipboardSyncUpload
typealias ClipboardCloudPushResult = ClipboardSyncPushResult
typealias ClipboardCloudPulledRecord = ClipboardSyncPulledRecord
typealias ClipboardCloudPullBatch = ClipboardSyncPullBatch

struct ClipboardSyncAcknowledgement: Equatable, Sendable {
    var queueIdentifiers: [Int64]
    var ledgerEntry: ClipboardSyncLedgerEntry
}

enum ClipboardRemoteApplyOutcome: Equatable, Sendable {
    case applied
    case ignoredOlderLocalVersion
    case unchanged
}

enum ClipboardSyncError: LocalizedError, Equatable {
    case invalidPayload
    case unsupportedPayloadVersion(Int)
    case metadataMismatch
    case invalidRecoveryCode
    case keyUnavailable
    case deviceUnavailable
    case handoffExpired

    var errorDescription: String? {
        switch self {
        case .invalidPayload:
            L10n.string("clipboard.sync.error.invalidPayload", "Der verschlüsselte Sync-Datensatz ist ungültig.")
        case .unsupportedPayloadVersion(let version):
            L10n.format("clipboard.sync.error.version", "Sync-Version %d wird nicht unterstützt.", version)
        case .metadataMismatch:
            L10n.string("clipboard.sync.error.metadata", "Die Sync-Metadaten stimmen nicht mit dem verschlüsselten Inhalt überein.")
        case .invalidRecoveryCode:
            L10n.string("clipboard.sync.error.recoveryCode", "Der Sync-Wiederherstellungscode ist ungültig.")
        case .keyUnavailable:
            L10n.string("clipboard.sync.error.keyUnavailable", "Der Sync-Schlüssel ist nicht verfügbar.")
        case .deviceUnavailable:
            L10n.string("clipboard.sync.error.deviceUnavailable", "Das ausgewählte Gerät ist nicht mehr verfügbar.")
        case .handoffExpired:
            L10n.string("clipboard.sync.error.handoffExpired", "Die gesendete Zwischenablage ist abgelaufen.")
        }
    }
}

enum ClipboardCloudSyncError: LocalizedError, Equatable {
    case accountUnavailable
    case missingEntitlement
    case networkUnavailable
    case serviceUnavailable(retryAfter: TimeInterval?)
    case quotaExceeded
    case permissionDenied
    case invalidRecord
    case partialFailure
    case serverRecordChanged
    case zoneUnavailable
    case unknown(code: Int)

    var errorDescription: String? {
        switch self {
        case .accountUnavailable:
            L10n.string("clipboard.sync.cloud.account", "iCloud ist für DisplayPilot nicht verfügbar.")
        case .missingEntitlement:
            L10n.string("clipboard.sync.cloud.entitlement", "Die installierte App besitzt keine gültige iCloud-Berechtigung.")
        case .networkUnavailable:
            L10n.string("clipboard.sync.cloud.network", "Die iCloud-Synchronisierung wartet auf eine Netzwerkverbindung.")
        case .serviceUnavailable:
            L10n.string("clipboard.sync.cloud.service", "iCloud ist vorübergehend nicht erreichbar.")
        case .quotaExceeded:
            L10n.string("clipboard.sync.cloud.quota", "Der verfügbare iCloud-Speicher reicht für die Synchronisierung nicht aus.")
        case .permissionDenied:
            L10n.string("clipboard.sync.cloud.permission", "iCloud hat den Zugriff auf die Clipboard-Daten abgelehnt.")
        case .invalidRecord:
            L10n.string("clipboard.sync.cloud.record", "Ein verschlüsselter iCloud-Datensatz ist ungültig.")
        case .partialFailure:
            L10n.string("clipboard.sync.cloud.partial", "Ein Teil der iCloud-Änderungen konnte nicht synchronisiert werden.")
        case .serverRecordChanged:
            L10n.string("clipboard.sync.cloud.conflict", "Ein iCloud-Konflikt konnte noch nicht abgeglichen werden.")
        case .zoneUnavailable:
            L10n.string("clipboard.sync.cloud.zone", "Der private iCloud-Sync-Bereich ist nicht verfügbar.")
        case .unknown(let code):
            L10n.format("clipboard.sync.cloud.unknown", "iCloud-Synchronisierung fehlgeschlagen (Code %d).", code)
        }
    }
}
