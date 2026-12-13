import Foundation

struct DisplayPilotUIQAClipboardHygieneReceipt: Codable, Equatable, Sendable {
    struct PasteboardState: Codable, Equatable, Sendable {
        let changeCount: Int
        let containsItems: Bool
    }

    struct CountTransition: Codable, Equatable, Sendable {
        let before: Int
        let after: Int
    }

    let schemaVersion: Int
    let assessment: String
    let recordedAt: Date
    let generationA: PasteboardState
    let generationAWasCleared: Bool
    let generationB: PasteboardState
    let generationBWasWritten: Bool
    let staleGenerationAClearWasRejected: Bool
    let generationBWasPreserved: Bool
    let history: CountTransition
    let vault: CountTransition
    let passed: Bool
}

@MainActor
extension DisplayPilotUIQAMode {
    var clipboardHygieneAssessmentReceiptURL: URL {
        rootDirectory
            .appendingPathComponent("Receipts", isDirectory: true)
            .appendingPathComponent("clipboard-hygiene-assessment.json")
    }

    func performClipboardHygieneAssessment(
        coordinator: ClipboardAutoClearCoordinator,
        repositoryProvider: ClipboardRepositoryProvider,
        vault: any SensitiveClipboardVaultStoring
    ) async throws -> DisplayPilotUIQAClipboardHygieneReceipt {
        let repository = try repositoryProvider.repository()
        try await repository.prepare()
        let historyBefore = try await repository.recent(limit: 500, beforeSequence: nil).count
        let vaultBefore = try await vault.records(
            reason: "DisplayPilot UI QA Tresorbestand vor Hygiene-Prüfung"
        ).count

        let wasRunning = coordinator.isRunning
        coordinator.stop()
        coordinator.start()
        coordinator.monitorTask?.cancel()
        coordinator.monitorTask = nil
        defer {
            coordinator.stop()
            if wasRunning { coordinator.start() }
        }

        let generationA = coordinator.pasteboard.snapshot()
        let clearADecision = coordinator.attemptClear(
            generationA,
            reason: "internal UI QA generation A"
        )
        let afterGenerationAClear = coordinator.pasteboard.snapshot()
        let generationAWasCleared = clearADecision == .clear
            && generationA.containsItems
            && !afterGenerationAClear.containsItems
            && afterGenerationAClear.identity != generationA.identity

        let writtenGenerationB = coordinator.pasteboard.replaceText(
            "DisplayPilot UI QA Generation B",
            ifMatches: afterGenerationAClear.identity
        )
        let generationB = writtenGenerationB ?? coordinator.pasteboard.snapshot()
        let generationBWasWritten = writtenGenerationB?.containsItems == true
            && generationB.identity != afterGenerationAClear.identity

        let staleADecision = coordinator.attemptClear(
            generationA,
            reason: "internal UI QA targeted stale generation A"
        )
        let afterStaleAttempt = coordinator.pasteboard.snapshot()
        let staleGenerationAClearWasRejected = staleADecision == .stale
        let generationBWasPreserved = afterStaleAttempt.identity == generationB.identity
            && afterStaleAttempt.containsItems

        let historyAfter = try await repository.recent(limit: 500, beforeSequence: nil).count
        let vaultAfter = try await vault.records(
            reason: "DisplayPilot UI QA Tresorbestand nach Hygiene-Prüfung"
        ).count
        let history = DisplayPilotUIQAClipboardHygieneReceipt.CountTransition(
            before: historyBefore,
            after: historyAfter
        )
        let vaultCounts = DisplayPilotUIQAClipboardHygieneReceipt.CountTransition(
            before: vaultBefore,
            after: vaultAfter
        )
        let passed = generationAWasCleared
            && generationBWasWritten
            && staleGenerationAClearWasRejected
            && generationBWasPreserved
            && history.before == history.after
            && vaultCounts.before == vaultCounts.after
        let receipt = DisplayPilotUIQAClipboardHygieneReceipt(
            schemaVersion: 1,
            assessment: "clipboard-hygiene-generation-race-v1",
            recordedAt: Date(),
            generationA: .init(
                changeCount: generationA.identity.changeCount,
                containsItems: generationA.containsItems
            ),
            generationAWasCleared: generationAWasCleared,
            generationB: .init(
                changeCount: generationB.identity.changeCount,
                containsItems: generationB.containsItems
            ),
            generationBWasWritten: generationBWasWritten,
            staleGenerationAClearWasRejected: staleGenerationAClearWasRejected,
            generationBWasPreserved: generationBWasPreserved,
            history: history,
            vault: vaultCounts,
            passed: passed
        )
        try writeClipboardHygieneAssessmentReceipt(receipt)
        guard passed else { throw DisplayPilotUIQAError.clipboardHygieneAssessmentFailed }
        return receipt
    }

    private func writeClipboardHygieneAssessmentReceipt(
        _ receipt: DisplayPilotUIQAClipboardHygieneReceipt
    ) throws {
        let url = clipboardHygieneAssessmentReceiptURL
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try FileManager.default.setAttributes(
            [.posixPermissions: 0o700],
            ofItemAtPath: url.deletingLastPathComponent().path
        )
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        try encoder.encode(receipt).write(to: url, options: .atomic)
        try FileManager.default.setAttributes(
            [.posixPermissions: 0o600],
            ofItemAtPath: url.path
        )
    }
}
