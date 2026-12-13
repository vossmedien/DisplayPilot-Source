import Foundation

actor ClipboardOCREnrichmentQueue {
    private let repository: any ClipboardRepository
    private let recognizer: any ClipboardOCRRecognizing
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
        recognizer: any ClipboardOCRRecognizing = VisionClipboardOCRService(),
        secretDetector: ClipboardSecretDetector = ClipboardSecretDetector(),
        featureRuntimeAccessProvider: @escaping ClipboardFeatureRuntimeAccessProvider = { _ in true },
        maximumPendingItems: Int = 8
    ) {
        self.repository = repository
        self.recognizer = recognizer
        self.secretDetector = secretDetector
        self.featureRuntimeAccessProvider = featureRuntimeAccessProvider
        self.maximumPendingItems = min(max(maximumPendingItems, 1), 32)
    }

    func enqueue(_ item: ClipboardItem) async {
        let enqueueGeneration = generation
        guard !Task.isCancelled else { return }
        let allowsOCR = await featureRuntimeAccessProvider(.clipboardOCR)
        guard !Task.isCancelled,
              enqueueGeneration == generation,
              allowsOCR,
              item.representations.contains(where: { $0.kind == .image }),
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
        while !Task.isCancelled, currentGeneration == generation, !pendingItems.isEmpty {
            let allowsOCR = await featureRuntimeAccessProvider(.clipboardOCR)
            guard !Task.isCancelled, currentGeneration == generation else { break }
            guard allowsOCR else {
                invalidateCurrentWorker(generation: currentGeneration)
                return
            }
            guard !pendingItems.isEmpty else { continue }
            let item = pendingItems.removeFirst()
            pendingIDs.remove(item.id)
            do {
                guard let text = try await recognizer.recognizeText(in: item),
                      !Task.isCancelled,
                      currentGeneration == generation
                else { continue }
                let stillAllowsOCR = await featureRuntimeAccessProvider(.clipboardOCR)
                guard !Task.isCancelled, currentGeneration == generation else { break }
                guard stillAllowsOCR else {
                    invalidateCurrentWorker(generation: currentGeneration)
                    return
                }
                if secretDetector.containsLikelySecret(in: text) {
                    try await repository.delete(id: item.id)
                    NotificationCenter.default.post(name: .displayPilotClipboardLibraryDidChange, object: nil)
                } else {
                    try await repository.updateOCRText(itemID: item.id, text: text)
                }
            } catch is CancellationError {
                break
            } catch {
                DisplayPilotLog.clipboard.error("Clipboard OCR enrichment failed without content disclosure")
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
