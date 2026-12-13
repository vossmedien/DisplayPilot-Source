import Foundation
actor ClipboardCaptureProcessor {
    private let repository: any ClipboardRepository
    private let privacyFilter: any ClipboardPrivacyFiltering
    private let sensitiveVault: any SensitiveClipboardVaultStoring
    let secretDetector: ClipboardSecretDetector
    private let classifier: any ClipboardClassifying
    private let itemFactory: ClipboardItemFactory
    private let ocrQueue: ClipboardOCREnrichmentQueue
    private let categorizationQueue: any ClipboardCategorizationEnriching
    private let featureRuntimeAccessProvider: ClipboardFeatureRuntimeAccessProvider
    private let liveSettingsSnapshot: (@MainActor @Sendable () -> ClipboardSettings)?
    private let now: @Sendable () -> Date
    private var settings: ClipboardSettings
    private var nextCleanupAt = Date.distantPast

    init(
        repository: any ClipboardRepository,
        settings: ClipboardSettings,
        privacyFilter: any ClipboardPrivacyFiltering = ClipboardPrivacyFilter(),
        sensitiveVault: any SensitiveClipboardVaultStoring = SensitiveClipboardVaultService.shared,
        secretDetector: ClipboardSecretDetector = ClipboardSecretDetector(),
        classifier: any ClipboardClassifying = RuleBasedClipboardClassifier(),
        itemFactory: ClipboardItemFactory = ClipboardItemFactory(),
        ocrQueue: ClipboardOCREnrichmentQueue? = nil,
        categorizationQueue: (any ClipboardCategorizationEnriching)? = nil,
        featureRuntimeAccessProvider: @escaping ClipboardFeatureRuntimeAccessProvider = { _ in true },
        liveSettingsSnapshot: (@MainActor @Sendable () -> ClipboardSettings)? = nil,
        now: @escaping @Sendable () -> Date = Date.init
    ) {
        self.repository = repository
        self.settings = settings.normalized()
        self.privacyFilter = privacyFilter
        self.sensitiveVault = sensitiveVault
        self.secretDetector = secretDetector
        self.classifier = classifier
        self.itemFactory = itemFactory
        self.ocrQueue = ocrQueue ?? ClipboardOCREnrichmentQueue(
            repository: repository,
            featureRuntimeAccessProvider: featureRuntimeAccessProvider
        )
        self.categorizationQueue = categorizationQueue ?? ClipboardCategorizationQueue(
            repository: repository,
            featureRuntimeAccessProvider: featureRuntimeAccessProvider
        )
        self.featureRuntimeAccessProvider = featureRuntimeAccessProvider
        self.liveSettingsSnapshot = liveSettingsSnapshot
        self.now = now
    }

    func prepare() async throws {
        try await repository.prepare()
    }

    func update(settings: ClipboardSettings) async {
        self.settings = settings.normalized()
        let allowsHistory = await featureRuntimeAccessProvider(.clipboardHistory)
        let allowsOCR = await featureRuntimeAccessProvider(.clipboardOCR)
        let allowsCategorization = await featureRuntimeAccessProvider(.clipboardCategorization)
        if !allowsHistory || !self.settings.isOCREnabled || !allowsOCR { await ocrQueue.stop() }
        if !allowsHistory || !self.settings.isOnDeviceCategorizationEnabled || !allowsCategorization {
            await categorizationQueue.stop()
        }
    }

    func stop() async {
        await ocrQueue.stop()
        await categorizationQueue.stop()
    }

    func process(_ candidate: ClipboardCaptureCandidate) async -> ClipboardCaptureOutcome {
        await process(candidate, preparedItem: nil)
    }

    func processUserGenerated(_ item: ClipboardItem) async -> ClipboardCaptureOutcome {
        let candidate = ClipboardCaptureCandidate(
            representations: item.representations,
            source: item.source,
            occurredAt: item.occurredAt,
            observedAt: item.observedAt,
            pasteboardTypes: Set(item.representations.map(\.typeIdentifier)),
            selfWriteToken: nil
        )
        return await process(candidate, preparedItem: item)
    }

    private func process(
        _ candidate: ClipboardCaptureCandidate,
        preparedItem: ClipboardItem?
    ) async -> ClipboardCaptureOutcome {
        guard !Task.isCancelled else { return .failed }
        let initiallyAllowsHistory = await featureRuntimeAccessProvider(.clipboardHistory)
        guard !Task.isCancelled else { return .failed }
        guard initiallyAllowsHistory else { return .rejected(.disabled) }
        let initialSettings = await currentSettings()
        guard !Task.isCancelled else { return .failed }
        switch privacyFilter.decision(for: candidate, settings: initialSettings) {
        case .reject(let reason):
            DisplayPilotLog.clipboard.debug(
                "Clipboard capture rejected reason=\(reason.rawValue, privacy: .public)"
            )
            return .rejected(reason)
        case .protectDetectedSecret:
            return await protect(candidate, preferredTitle: preparedItem?.title)
        case .accept:
            break
        }

        do {
            let classifications = await classifier.classifications(for: candidate)
            try Task.checkCancellation()
            var item = preparedItem ?? itemFactory.makeItem(from: candidate, classifications: classifications)
            item.classifications.formUnion(classifications)
            let stillAllowsHistory = await featureRuntimeAccessProvider(.clipboardHistory)
            let commitSettings = await currentSettings()
            try Task.checkCancellation()
            guard stillAllowsHistory else { return .rejected(.disabled) }
            switch privacyFilter.decision(for: candidate, settings: commitSettings) {
            case .reject(let reason):
                return .rejected(reason)
            case .protectDetectedSecret:
                return await protect(candidate, preferredTitle: preparedItem?.title)
            case .accept:
                break
            }
            var result = try await repository.upsert(item)
            result.automationMetadata = ClipboardAutomationMetadata(
                kind: item.kind,
                sourceBundleIdentifier: item.source.bundleIdentifier,
                displayIdentifier: item.source.displayIdentifier,
                workspaceIdentifier: item.source.workspaceIdentifier,
                projectIdentifier: item.source.projectIdentifier
            )
            let appRule = commitSettings.appRule(for: candidate.source.bundleIdentifier)
            if !Task.isCancelled,
               commitSettings.isOCREnabled, appRule?.allowsOCR != false, result.wasInserted,
               await featureRuntimeAccessProvider(.clipboardOCR), commitSettings.isOCREnabled {
                await ocrQueue.enqueue(item)
            }
            if !Task.isCancelled, commitSettings.isOnDeviceCategorizationEnabled, result.wasInserted,
               await featureRuntimeAccessProvider(.clipboardCategorization),
               commitSettings.isOnDeviceCategorizationEnabled {
                await categorizationQueue.enqueue(item)
            }
            if !Task.isCancelled {
                let allowsHistoryCleanup = await featureRuntimeAccessProvider(.clipboardHistory)
                if !Task.isCancelled, allowsHistoryCleanup {
                    do {
                        try await performCleanupIfNeeded(settings: commitSettings)
                    } catch is CancellationError {
                        return .stored(result)
                    } catch {
                        DisplayPilotLog.clipboard.error("Clipboard cleanup failed after capture commit")
                    }
                }
            }
            DisplayPilotLog.clipboard.debug(
                "Clipboard capture stored inserted=\(result.wasInserted, privacy: .public) copyCount=\(result.copyCount, privacy: .public)"
            )
            return .stored(result)
        } catch is CancellationError {
            return .failed
        } catch {
            DisplayPilotLog.clipboard.error("Clipboard capture persistence failed without content disclosure")
            return .failed
        }
    }

    private func protect(
        _ candidate: ClipboardCaptureCandidate,
        preferredTitle: String? = nil
    ) async -> ClipboardCaptureOutcome {
        guard !Task.isCancelled else { return .failed }
        guard let text = protectedText(in: candidate) else { return .rejected(.confidential) }
        let title = preferredTitle?.trimmingCharacters(in: .whitespacesAndNewlines)
            ?? candidate.source.applicationName?.trimmingCharacters(in: .whitespacesAndNewlines)
        let safeTitle = title.flatMap { $0.isEmpty ? nil : $0 }
            ?? L10n.string("clipboard.vault.capture.title", "Geschützter Zwischenablage-Inhalt")
        do {
            let allowsHistory = await featureRuntimeAccessProvider(.clipboardHistory)
            let commitSettings = await currentSettings()
            try Task.checkCancellation()
            guard allowsHistory else { return .rejected(.disabled) }
            switch privacyFilter.decision(for: candidate, settings: commitSettings) {
            case .protectDetectedSecret:
                break
            case .reject(let reason):
                return .rejected(reason)
            case .accept:
                // Never downgrade a vault-routed secret into ordinary history mid-flight.
                return .rejected(.confidential)
            }
            let record = try await sensitiveVault.saveAutomatically(
                text: text,
                title: safeTitle,
                sourceExtensionID: candidate.source.bundleIdentifier ?? "clipboard.capture",
                sourceWebURL: candidate.source.webURL
            )
            DisplayPilotLog.clipboard.notice("Detected clipboard secret stored in protected vault")
            return .protected(record.id)
        } catch is CancellationError {
            return .failed
        } catch SensitiveClipboardVaultError.captureLimitReached {
            // Nothing evictable: the user-saved protected records must stay and
            // the skipped capture is reported instead of silently dropping it.
            return .rejected(.vaultFull)
        } catch {
            DisplayPilotLog.clipboard.error("Protected clipboard capture failed without content disclosure")
            return .rejected(.confidential)
        }
    }

    private func currentSettings() async -> ClipboardSettings {
        guard let liveSettingsSnapshot else { return settings }
        let snapshot = await liveSettingsSnapshot()
        return snapshot.normalized()
    }

    private func performCleanupIfNeeded(settings: ClipboardSettings) async throws {
        let date = now()
        guard date >= nextCleanupAt else { return }
        _ = try await repository.cleanup(
            expiredBefore: settings.retention.expirationDate(relativeTo: date),
            maximumStorageBytes: settings.maximumStorageBytes
        )
        nextCleanupAt = date.addingTimeInterval(5 * 60)
    }
}
