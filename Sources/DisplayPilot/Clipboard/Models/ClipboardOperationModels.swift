import Foundation

struct PasteDestinationContext: Codable, Equatable, Sendable {
    var processIdentifier: Int32
    var bundleIdentifier: String?
    var windowIdentifier: UInt32?
    var displayIdentifier: String?
    var capturedAt: Date
}

struct ClipboardSearchQuery: Equatable, Sendable {
    var text: String
    var kinds: Set<ClipboardItemKind>
    var classifications: Set<ClipboardClassification>
    var sourceBundleIdentifiers: Set<String>
    var deviceIdentifiers: Set<String>
    var displayIdentifiers: Set<String>
    var workspaceIdentifiers: Set<String>
    var projectIdentifiers: Set<String>
    var dateRange: ClosedRange<Date>?
    var pinnedOnly: Bool
    var limit: Int

    init(
        text: String = "",
        kinds: Set<ClipboardItemKind> = [],
        classifications: Set<ClipboardClassification> = [],
        sourceBundleIdentifiers: Set<String> = [],
        deviceIdentifiers: Set<String> = [],
        displayIdentifiers: Set<String> = [],
        workspaceIdentifiers: Set<String> = [],
        projectIdentifiers: Set<String> = [],
        dateRange: ClosedRange<Date>? = nil,
        pinnedOnly: Bool = false,
        limit: Int = 100
    ) {
        self.text = text
        self.kinds = kinds
        self.classifications = classifications
        self.sourceBundleIdentifiers = sourceBundleIdentifiers
        self.deviceIdentifiers = deviceIdentifiers
        self.displayIdentifiers = displayIdentifiers
        self.workspaceIdentifiers = workspaceIdentifiers
        self.projectIdentifiers = projectIdentifiers
        self.dateRange = dateRange
        self.pinnedOnly = pinnedOnly
        self.limit = min(max(limit, 1), 500)
    }
}

struct ClipboardCaptureCandidate: Equatable, Sendable {
    var representations: [ClipboardRepresentation]
    var source: ClipboardSource
    var occurredAt: Date
    var observedAt: Date
    var pasteboardTypes: Set<String>
    var selfWriteToken: String? = nil
}

enum ClipboardRejectionReason: String, Codable, Sendable {
    case disabled
    case paused
    case ignoredApplication
    case ignoredType
    case confidential
    case transient
    case selfWrite
    case unsupported
    case oversized
    case queueFull
    case vaultFull
}

enum ClipboardPrivacyDecision: Equatable, Sendable {
    case accept
    case protectDetectedSecret
    case reject(ClipboardRejectionReason)
}

enum ClipboardDatabaseHealth: Equatable, Sendable {
    case unavailable
    case healthy(schemaVersion: Int)
    case corrupt
    case encryptionUnavailable
    case requiresMigration(foundVersion: Int)
}

struct ClipboardRepositoryCleanupResult: Equatable, Sendable {
    var removedItemCount: Int
    var removedBlobCount: Int
    var reclaimedBytes: Int64
}

struct ClipboardSensitiveHistoryScanResult: Equatable, Sendable {
    var scannedItemCount: Int
    var matchedItemIDs: Set<String>

    var matchedItemCount: Int { matchedItemIDs.count }
}

struct ClipboardUpsertResult: Equatable, Sendable {
    var itemID: String
    var wasInserted: Bool
    var copyCount: Int
    var automationMetadata: ClipboardAutomationMetadata? = nil
}

struct ClipboardHistoricalImportResult: Equatable, Sendable {
    var importedCount: Int
    var duplicateCount: Int
    var rejectedCount: Int
    var failedCount: Int
}

enum ClipboardCaptureOutcome: Equatable, Sendable {
    case stored(ClipboardUpsertResult)
    case protected(String)
    case rejected(ClipboardRejectionReason)
    case failed
}
