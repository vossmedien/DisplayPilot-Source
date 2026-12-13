import Foundation

actor ClipboardSensitiveHistoryScanner: ClipboardSensitiveHistoryScanning {
    private let detector: ClipboardSecretDetector
    private let pageSize: Int

    init(
        detector: ClipboardSecretDetector = ClipboardSecretDetector(),
        pageSize: Int = 250
    ) {
        self.detector = detector
        self.pageSize = min(max(pageSize, 1), 500)
    }

    func scan(repository: any ClipboardHistoryReading) async throws -> ClipboardSensitiveHistoryScanResult {
        var beforeSequence: Int64?
        var scannedItemCount = 0
        var matchedItemIDs: Set<String> = []

        while true {
            try Task.checkCancellation()
            let items = try await repository.recent(limit: pageSize, beforeSequence: beforeSequence)
            guard !items.isEmpty else { break }
            scannedItemCount += items.count
            for item in items where containsLikelySecret(in: item) {
                matchedItemIDs.insert(item.id)
            }
            guard items.count == pageSize, let nextSequence = items.last?.sequence else { break }
            beforeSequence = nextSequence
        }

        return ClipboardSensitiveHistoryScanResult(
            scannedItemCount: scannedItemCount,
            matchedItemIDs: matchedItemIDs
        )
    }

    private func containsLikelySecret(in item: ClipboardItem) -> Bool {
        if let title = item.title, detector.containsLikelySecret(in: title) { return true }
        if let ocrText = item.ocrText, detector.containsLikelySecret(in: ocrText) { return true }
        return item.representations.lazy
            .compactMap(\.stringValue)
            .contains(where: detector.containsLikelySecret)
    }
}
