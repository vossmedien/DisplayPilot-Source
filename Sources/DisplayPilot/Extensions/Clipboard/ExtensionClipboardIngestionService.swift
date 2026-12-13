import AppKit
import Foundation
import ImageIO

actor ExtensionClipboardIngestionService: ExtensionClipboardIngesting {
    let extensionID: DisplayPilotExtensionID
    let extensionName: String
    let localDevice: LocalDeviceIdentity
    private let settingsSnapshot: @MainActor @Sendable () -> ClipboardSettings
    private let repositoryProvider: ClipboardRepositoryProvider
    private let secretDetector: ClipboardSecretDetector
    private let featureRuntimeAccessProvider: ClipboardFeatureRuntimeAccessProvider
    private let onRepositoryChanged: @MainActor @Sendable () -> Void
    private let writeCoordinator: ClipboardWriteCoordinator

    @MainActor
    init(
        extensionID: DisplayPilotExtensionID,
        extensionName: String,
        localDevice: LocalDeviceIdentity,
        settingsStore: DisplayPilotSettingsStore,
        repositoryProvider: ClipboardRepositoryProvider,
        pasteboardWriter: any ClipboardPasteboardWriting = NativeClipboardPasteboardWriter(),
        sensitiveVault: any SensitiveClipboardVaultStoring = SensitiveClipboardVaultService.shared,
        featureRuntimeAccessProvider: @escaping ClipboardFeatureRuntimeAccessProvider = { _ in true },
        onRepositoryChanged: @escaping @MainActor @Sendable () -> Void = {}
    ) {
        self.extensionID = extensionID
        self.extensionName = extensionName
        self.localDevice = localDevice
        self.settingsSnapshot = { [weak settingsStore] in
            settingsStore?.settings.clipboard ?? ClipboardSettings()
        }
        self.repositoryProvider = repositoryProvider
        self.secretDetector = ClipboardSecretDetector()
        self.featureRuntimeAccessProvider = featureRuntimeAccessProvider
        self.onRepositoryChanged = onRepositoryChanged
        let extensionFeatureID = DisplayPilotFeatureID.extensionFeature(extensionID)
        let scopedRuntimeAccessProvider: ClipboardFeatureRuntimeAccessProvider = { featureID in
            featureRuntimeAccessProvider(extensionFeatureID)
                && featureRuntimeAccessProvider(featureID)
        }
        self.writeCoordinator = ClipboardWriteCoordinator(
            generatedContentRecorder: ClipboardUserGeneratedContentRecorder(
                settingsStore: settingsStore,
                repositoryProvider: repositoryProvider,
                sensitiveVault: sensitiveVault,
                featureRuntimeAccessProvider: scopedRuntimeAccessProvider
            ),
            pasteboardWriter: ExtensionRuntimeGatedPasteboardWriter(
                extensionID: extensionID,
                writer: pasteboardWriter,
                featureRuntimeAccessProvider: featureRuntimeAccessProvider
            ),
            generatedContentCommitHandler: { outcome in
                switch outcome {
                case .stored, .protected:
                    await onRepositoryChanged()
                case .rejected, .failed:
                    break
                }
            },
            generatedContentPublicationValidator: { persistence in
                try await requireExtensionClipboardRuntimeAccess(
                    extensionID: extensionID,
                    requiresClipboardHistory: persistence == .recordIfEnabled,
                    featureRuntimeAccessProvider: featureRuntimeAccessProvider
                )
            }
        )
    }

    func ingest(
        _ artifact: DisplayPilotExtensionArtifact,
        policy: ExtensionClipboardPolicy
    ) async throws -> ExtensionClipboardResult {
        let interval = DisplayPilotPerformanceTracer.begin("Extension-Clipboard-Ingestion", budgetMilliseconds: 150)
        defer { DisplayPilotPerformanceTracer.end(interval) }
        let requiresClipboardHistory = switch policy {
        case .copyOnly: false
        case .copyAndStore: true
        }
        try await requireRuntimeAccess(requiresClipboardHistory: requiresClipboardHistory)
        let settings = await settingsSnapshot().normalized()
        try await requireRuntimeAccess(requiresClipboardHistory: requiresClipboardHistory)
        var item = try makeItem(artifact, settings: settings)
        if case .copyAndStore(let collectionIDs, let isPinned) = policy {
            item.collectionIDs = Set(collectionIDs.prefix(32))
            item.isPinned = isPinned
        }
        let sensitive = secretDetector.containsLikelySecret(in: item.searchableText)
        let persistence: ClipboardGeneratedContentPersistencePolicy = switch policy {
        case .copyOnly: .doNotRecord
        case .copyAndStore: .recordIfEnabled
        }
        try await requireRuntimeAccess(requiresClipboardHistory: requiresClipboardHistory)
        let result = try await writeCoordinator.perform(.newUserGeneratedContent(
            ClipboardPasteboardWriteRequest(item: item, asPlainText: artifact.prefersPlainText),
            persistence: persistence
        ))
        guard case .newUserGeneratedContent(let captureOutcome) = result else {
            throw ClipboardWriteCoordinatorError.persistenceFailed
        }
        try await requireRuntimeAccess(requiresClipboardHistory: requiresClipboardHistory)

        switch captureOutcome {
        case .stored(let stored):
            try Task.checkCancellation()
            return ExtensionClipboardResult(
                didCopy: true,
                storedItemID: stored.itemID,
                wasSensitive: false
            )
        case .protected(let recordID):
            try Task.checkCancellation()
            return ExtensionClipboardResult(
                didCopy: true,
                storedItemID: nil,
                wasSensitive: true,
                protectedVaultItemID: recordID
            )
        case .rejected(let reason):
            return ExtensionClipboardResult(
                didCopy: true,
                storedItemID: nil,
                wasSensitive: sensitive || reason == .confidential
            )
        case .failed:
            throw ClipboardWriteCoordinatorError.persistenceFailed
        case nil:
            return ExtensionClipboardResult(
                didCopy: true,
                storedItemID: nil,
                wasSensitive: sensitive
            )
        }
    }

    func saveSnippet(
        _ artifact: ExtensionTextArtifact,
        name: String,
        collectionIDs: Set<String>
    ) async throws -> String {
        try await requireRuntimeAccess(requiresClipboardHistory: true)
        let text = String(artifact.text.prefix(200_000))
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw DisplayPilotExtensionError.invalidPayload
        }
        guard !secretDetector.containsLikelySecret(in: text) else {
            throw ExtensionClipboardIngestionError.sensitiveSnippet
        }
        let repository = try await MainActor.run { try repositoryProvider.repository() }
        try await requireRuntimeAccess(requiresClipboardHistory: true)
        try await repository.prepare()
        try await requireRuntimeAccess(requiresClipboardHistory: true)
        let fallbackName = title(for: text) ?? L10n.string("extension.ocr.snippet.untitled", "Bildschirmtext")
        let snippet = ClipboardSnippet(
            name: String((name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? fallbackName : name).prefix(160)),
            template: text,
            collectionIDs: Set(collectionIDs.prefix(32))
        )
        try await requireRuntimeAccess(requiresClipboardHistory: true)
        try await repository.saveSnippet(snippet)
        await onRepositoryChanged()
        try await requireRuntimeAccess(requiresClipboardHistory: true)
        return snippet.id
    }

    func availableCollections() async throws -> [ClipboardCollection] {
        try await requireRuntimeAccess(requiresClipboardHistory: true)
        let repository = try await MainActor.run { try repositoryProvider.repository() }
        try await requireRuntimeAccess(requiresClipboardHistory: true)
        try await repository.prepare()
        try await requireRuntimeAccess(requiresClipboardHistory: true)
        let collections = try await repository.collections().sorted {
            $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
        }
        try await requireRuntimeAccess(requiresClipboardHistory: true)
        return collections
    }

    func ensureDefaultCollection() async throws -> ClipboardCollection {
        try await requireRuntimeAccess(requiresClipboardHistory: true)
        let repository = try await MainActor.run { try repositoryProvider.repository() }
        try await requireRuntimeAccess(requiresClipboardHistory: true)
        try await repository.prepare()
        try await requireRuntimeAccess(requiresClipboardHistory: true)
        let id = "displaypilot.extension.\(extensionID.rawValue.split(separator: ".").last ?? "tool")"
        let collections = try await repository.collections()
        try await requireRuntimeAccess(requiresClipboardHistory: true)
        if let existing = collections.first(where: { $0.id == id }) {
            return existing
        }
        let colorHex = extensionID == .colorSampler ? "#FF9F0A" : "#0A84FF"
        let collection = ClipboardCollection(id: id, name: extensionName, colorHex: colorHex)
        try await requireRuntimeAccess(requiresClipboardHistory: true)
        try await repository.saveCollection(collection)
        await onRepositoryChanged()
        try await requireRuntimeAccess(requiresClipboardHistory: true)
        return collection
    }

    private func requireRuntimeAccess(requiresClipboardHistory: Bool) async throws {
        try await requireExtensionClipboardRuntimeAccess(
            extensionID: extensionID,
            requiresClipboardHistory: requiresClipboardHistory,
            featureRuntimeAccessProvider: featureRuntimeAccessProvider
        )
    }
}

private func requireExtensionClipboardRuntimeAccess(
    extensionID: DisplayPilotExtensionID,
    requiresClipboardHistory: Bool,
    featureRuntimeAccessProvider: ClipboardFeatureRuntimeAccessProvider
) async throws {
    try Task.checkCancellation()
    let extensionFeatureID = DisplayPilotFeatureID.extensionFeature(extensionID)
    let access = await MainActor.run {
        (
            extension: featureRuntimeAccessProvider(extensionFeatureID),
            history: !requiresClipboardHistory || featureRuntimeAccessProvider(.clipboardHistory)
        )
    }
    try Task.checkCancellation()
    guard access.extension else {
        throw DisplayPilotExtensionError.unavailable(extensionID)
    }
    guard access.history else {
        throw DisplayPilotExtensionError.capabilityDenied(.clipboardHistoryWrite)
    }
}
