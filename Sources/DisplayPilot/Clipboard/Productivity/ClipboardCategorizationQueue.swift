import Foundation

actor ClipboardCategorizationQueue: ClipboardCategorizationEnriching {
    private let repository: any ClipboardRepository
    private let classifier: any ClipboardSemanticClassifying
    private let secretDetector: ClipboardSecretDetector
    private let featureRuntimeAccessProvider: ClipboardFeatureRuntimeAccessProvider
    private let maximumPendingItems: Int
    private var pendingItems: [ClipboardItem] = []
    private var pendingIDs: Set<String> = []
    private var worker: Task<Void, Never>?
    private var activeWorkerGenerations: Set<Int> = []
    private var generation = 0

    init(
        repository: any ClipboardRepository,
        classifier: any ClipboardSemanticClassifying = FoundationModelClipboardClassifier(),
        secretDetector: ClipboardSecretDetector = ClipboardSecretDetector(),
        featureRuntimeAccessProvider: @escaping ClipboardFeatureRuntimeAccessProvider = { _ in true },
        maximumPendingItems: Int = 8
    ) {
        self.repository = repository
        self.classifier = classifier
        self.secretDetector = secretDetector
        self.featureRuntimeAccessProvider = featureRuntimeAccessProvider
        self.maximumPendingItems = min(max(maximumPendingItems, 1), 32)
    }

    func enqueue(_ item: ClipboardItem) async {
        let text = item.searchableText.trimmingCharacters(in: .whitespacesAndNewlines)
        let enqueueGeneration = generation
        guard !Task.isCancelled else { return }
        let allowsCategorization = await featureRuntimeAccessProvider(.clipboardCategorization)
        guard !Task.isCancelled,
              enqueueGeneration == generation,
              allowsCategorization,
              !text.isEmpty,
              !secretDetector.containsLikelySecret(in: text),
              !pendingIDs.contains(item.id),
              pendingItems.count < maximumPendingItems
        else { return }
        pendingItems.append(item)
        pendingIDs.insert(item.id)
        guard worker == nil else { return }
        let currentGeneration = generation
        activeWorkerGenerations.insert(currentGeneration)
        worker = Task { [weak self] in await self?.drain(generation: currentGeneration) }
    }

    func stop() {
        generation += 1
        worker?.cancel()
        worker = nil
        pendingItems.removeAll(keepingCapacity: false)
        pendingIDs.removeAll(keepingCapacity: false)
    }

    func waitUntilIdle() async {
        while worker != nil || !activeWorkerGenerations.isEmpty {
            try? await Task.sleep(for: .milliseconds(2))
        }
    }

    private func drain(generation currentGeneration: Int) async {
        defer { workerDidFinish(generation: currentGeneration) }
        let initiallyAllowsCategorization = await featureRuntimeAccessProvider(.clipboardCategorization)
        guard !Task.isCancelled, currentGeneration == generation else { return }
        guard initiallyAllowsCategorization else {
            invalidateCurrentWorker(generation: currentGeneration)
            return
        }
        let classifierIsAvailable = await classifier.isAvailable
        guard !Task.isCancelled, currentGeneration == generation else { return }
        guard classifierIsAvailable else {
            invalidateCurrentWorker(generation: currentGeneration)
            return
        }
        while !Task.isCancelled, currentGeneration == generation, !pendingItems.isEmpty {
            let allowsCategorization = await featureRuntimeAccessProvider(.clipboardCategorization)
            guard !Task.isCancelled, currentGeneration == generation else { break }
            guard allowsCategorization else {
                invalidateCurrentWorker(generation: currentGeneration)
                return
            }
            guard !pendingItems.isEmpty else { continue }
            let item = pendingItems.removeFirst()
            pendingIDs.remove(item.id)
            do {
                let values = try await classifier.classifications(for: item.searchableText)
                guard !Task.isCancelled, currentGeneration == generation, !values.isEmpty else { continue }
                let stillAllowsCategorization = await featureRuntimeAccessProvider(.clipboardCategorization)
                guard !Task.isCancelled, currentGeneration == generation else { break }
                guard stillAllowsCategorization else {
                    invalidateCurrentWorker(generation: currentGeneration)
                    return
                }
                try await repository.updateClassifications(itemID: item.id, classifications: values)
                NotificationCenter.default.post(name: .displayPilotClipboardLibraryDidChange, object: nil)
            } catch is CancellationError {
                break
            } catch {
                DisplayPilotLog.clipboard.error("Clipboard on-device categorization failed without content disclosure")
            }
        }
    }

    private func invalidateCurrentWorker(generation currentGeneration: Int) {
        guard currentGeneration == generation else { return }
        generation += 1
        worker = nil
        pendingItems.removeAll(keepingCapacity: false)
        pendingIDs.removeAll(keepingCapacity: false)
    }

    private func workerDidFinish(generation currentGeneration: Int) {
        activeWorkerGenerations.remove(currentGeneration)
        if currentGeneration == generation { worker = nil }
    }
}
