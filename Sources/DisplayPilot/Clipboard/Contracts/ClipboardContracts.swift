import Foundation

protocol ClipboardMonitoring: AnyObject, Sendable {
    var events: AsyncStream<ClipboardCaptureCandidate> { get }
    func start() async throws
    func stop() async
}

protocol ClipboardPasteboardReading: Sendable {
    func changeCount() async -> Int
    func snapshot() async throws -> ClipboardPasteboardSnapshot
}

protocol ClipboardCopyIntentRecording: Sendable {
    func recordCopyIntent(_ intent: ClipboardCopyIntent) async
}

protocol ClipboardSourceResolving: Sendable {
    func currentSource(confidence: ClipboardSourceConfidence) async -> ClipboardSource
    func source(bundleIdentifier: String, confidence: ClipboardSourceConfidence) async -> ClipboardSource
    func source(processIdentifier: Int32, confidence: ClipboardSourceConfidence) async -> ClipboardSource
}

extension ClipboardSourceResolving {
    func source(
        processIdentifier: Int32,
        confidence: ClipboardSourceConfidence
    ) async -> ClipboardSource {
        await currentSource(confidence: confidence)
    }
}

protocol ClipboardHistoryReading: Sendable {
    func recent(limit: Int, beforeSequence: Int64?) async throws -> [ClipboardItem]
}

protocol ClipboardRepository: ClipboardHistoryReading {
    func prepare() async throws
    func health() async -> ClipboardDatabaseHealth
    func upsert(_ item: ClipboardItem) async throws -> ClipboardUpsertResult
    func recordCopy(itemID: String, at date: Date) async throws -> ClipboardUpsertResult?
    func importHistorical(_ item: ClipboardItem) async throws -> ClipboardUpsertResult
    func item(id: String) async throws -> ClipboardItem?
    func updateOCRText(itemID: String, text: String) async throws
    func updateClassifications(itemID: String, classifications: Set<ClipboardClassification>) async throws
    func delete(id: String) async throws
    func deleteItems(ids: Set<String>) async throws -> ClipboardRepositoryCleanupResult
    func deleteHistory(copiedAfter date: Date) async throws -> ClipboardRepositoryCleanupResult
    func deleteAll() async throws
    func resetStorageAndEncryption() async throws
    func cleanup(expiredBefore: Date?, maximumStorageBytes: Int64) async throws -> ClipboardRepositoryCleanupResult
}

protocol ClipboardRepositoryAccess:
    ClipboardRepository,
    ClipboardSearching,
    ClipboardLibraryRepository,
    ClipboardStackRepository,
    ClipboardSyncRepository {}

protocol ClipboardSearching: Sendable {
    func search(_ query: ClipboardSearchQuery) async throws -> [ClipboardItem]
}

protocol ClipboardPasting: Sendable {
    func paste(
        _ item: ClipboardItem,
        to destination: PasteDestinationContext,
        asPlainText: Bool,
        dismissOverlay: @escaping @MainActor @Sendable () async -> Void
    ) async throws
    func pasteGenerated(
        _ item: ClipboardItem,
        to destination: PasteDestinationContext,
        asPlainText: Bool,
        dismissOverlay: @escaping @MainActor @Sendable () async -> Void
    ) async throws
    func copyOnly(_ item: ClipboardItem, asPlainText: Bool) async throws
    func copyGenerated(_ item: ClipboardItem, asPlainText: Bool) async throws
}

extension ClipboardPasting {
    func pasteGenerated(
        _ item: ClipboardItem,
        to destination: PasteDestinationContext,
        asPlainText: Bool,
        dismissOverlay: @escaping @MainActor @Sendable () async -> Void
    ) async throws {
        try await paste(
            item,
            to: destination,
            asPlainText: asPlainText,
            dismissOverlay: dismissOverlay
        )
    }

    /// Compatibility fallback for lightweight/test paste services. The native service
    /// overrides this method so generated content is recorded before publication.
    func copyGenerated(_ item: ClipboardItem, asPlainText: Bool) async throws {
        try await copyOnly(item, asPlainText: asPlainText)
    }
}

protocol ClipboardPasteboardWriting: Sendable {
    func write(_ item: ClipboardItem, asPlainText: Bool) async throws
}

protocol ClipboardPlainTextExtracting: Sendable {
    func text(from item: ClipboardItem) async -> String?
}

protocol ClipboardDestinationCapturing: Sendable {
    func captureDestination() async -> PasteDestinationContext?
    func captureBaseDestination() async -> PasteDestinationContext?
    func enrichDestination(_ destination: PasteDestinationContext) async -> PasteDestinationContext
}

extension ClipboardDestinationCapturing {
    func captureBaseDestination() async -> PasteDestinationContext? {
        await captureDestination()
    }

    func enrichDestination(_ destination: PasteDestinationContext) async -> PasteDestinationContext {
        destination
    }
}

@MainActor
protocol ClipboardImmediateDestinationCapturing: ClipboardDestinationCapturing {
    func captureBaseDestinationImmediately() -> PasteDestinationContext?
}

protocol ClipboardDestinationRestoring: Sendable {
    func restore(_ destination: PasteDestinationContext) async throws
}

protocol ClipboardPasteShortcutPosting: Sendable {
    func postPasteShortcut(to processIdentifier: Int32, preferKeyboardShortcut: Bool) async throws
}

extension ClipboardPasteShortcutPosting {
    func postPasteShortcut(to processIdentifier: Int32) async throws {
        try await postPasteShortcut(to: processIdentifier, preferKeyboardShortcut: false)
    }
}

protocol ClipboardPrivacyFiltering: Sendable {
    func decision(for candidate: ClipboardCaptureCandidate, settings: ClipboardSettings) -> ClipboardPrivacyDecision
}

protocol ClipboardSensitiveHistoryScanning: Sendable {
    func scan(repository: any ClipboardHistoryReading) async throws -> ClipboardSensitiveHistoryScanResult
}

protocol ClipboardClassifying: Sendable {
    func classifications(for candidate: ClipboardCaptureCandidate) async -> Set<ClipboardClassification>
}

protocol ClipboardCategorizationEnriching: Sendable {
    func enqueue(_ item: ClipboardItem) async
    func stop() async
}

protocol ClipboardSemanticClassifying: Sendable {
    var isAvailable: Bool { get async }
    func classifications(for text: String) async throws -> Set<ClipboardClassification>
}

protocol ClipboardCryptographic: Sendable {
    func seal(_ plaintext: Data, purpose: ClipboardCryptoPurpose, authenticatedContext: Data) async throws -> Data
    func open(_ envelope: Data, purpose: ClipboardCryptoPurpose, authenticatedContext: Data) async throws -> Data
    func blindToken(for value: Data, namespace: String) async throws -> Data
    func clearCachedKeys() async
    func eraseLocalKey() async throws
}

protocol ClipboardBlindIndexing: Sendable {
    func itemTokens(for text: String) async throws -> Set<Data>
    func queryTokens(for text: String) async throws -> Set<Data>
    func verifies(query: String, candidate: String) -> Bool
}

protocol ClipboardBlobStoring: Sendable {
    func write(_ data: Data, identifier: String, authenticatedContext: Data) async throws -> ClipboardBlobReference
    func read(_ reference: ClipboardBlobReference, authenticatedContext: Data) async throws -> Data
    func delete(_ reference: ClipboardBlobReference) async throws
    func removeAll() async throws
    func storedByteCount() async throws -> Int64
}

protocol ClipboardSyncing: Sendable {
    func prepare() async throws
    func pushPendingChanges() async throws
    func pullRemoteChanges() async throws
    func suspend() async
}

protocol ClipboardDeviceSyncing: ClipboardSyncing {
    func publishLocalDevice(alias: String, appVersion: String) async throws
    func knownDevices() async -> [ClipboardSyncDevice]
    func send(_ item: ClipboardItem, toDeviceIdentifier identifier: String) async throws
}

extension SQLiteClipboardRepository: ClipboardRepositoryAccess {}

struct ClipboardBlobReference: Codable, Equatable, Sendable {
    var identifier: String
    var encryptedByteCount: Int64
}
