import Foundation

enum ClipboardGeneratedContentPersistencePolicy: Equatable, Sendable {
    case recordIfEnabled
    case doNotRecord
}

struct ClipboardPasteboardWriteRequest: Equatable, Sendable {
    var item: ClipboardItem
    var asPlainText: Bool

    init(item: ClipboardItem, asPlainText: Bool) {
        self.item = item
        self.asPlainText = asPlainText
    }
}

enum ClipboardWriteIntent: Equatable, Sendable {
    case externalPasteboardChange(ClipboardCaptureCandidate)
    case newUserGeneratedContent(
        ClipboardPasteboardWriteRequest,
        persistence: ClipboardGeneratedContentPersistencePolicy
    )
    case replayExistingItem(ClipboardPasteboardWriteRequest)
    case internalPasteTransaction(ClipboardPasteboardWriteRequest)
}

enum ClipboardWriteCoordinatorOutcome: Equatable, Sendable {
    case externalPasteboardChange(ClipboardCaptureOutcome)
    case newUserGeneratedContent(ClipboardCaptureOutcome?)
    case replayedExistingItem
    case completedInternalPasteTransaction
}

enum ClipboardWriteCoordinatorError: Error, Equatable {
    case captureProcessorUnavailable
    case pasteboardWriterUnavailable
    case persistenceFailed
}

/// Owns the ordering contract between history/vault persistence and pasteboard writes.
///
/// New content is recorded before publication. Successful user replays update the
/// existing history/vault entry explicitly; internal transactions do not. All writes
/// stay self-marked, preventing a second capture through the native monitor.
actor ClipboardWriteCoordinator {
    private let captureProcessor: ClipboardCaptureProcessor?
    private let generatedContentRecorder: (any ClipboardUserGeneratedContentRecording)?
    private let existingItemCopyRecorder: (any ClipboardExistingItemCopyRecording)?
    private let pasteboardWriter: (any ClipboardPasteboardWriting)?
    private let generatedContentCommitHandler: @Sendable (ClipboardCaptureOutcome) async -> Void
    private let generatedContentPublicationValidator: @Sendable (
        ClipboardGeneratedContentPersistencePolicy
    ) async throws -> Void

    init(
        captureProcessor: ClipboardCaptureProcessor? = nil,
        generatedContentRecorder: (any ClipboardUserGeneratedContentRecording)? = nil,
        existingItemCopyRecorder: (any ClipboardExistingItemCopyRecording)? = nil,
        pasteboardWriter: (any ClipboardPasteboardWriting)? = nil,
        generatedContentCommitHandler: @escaping @Sendable (ClipboardCaptureOutcome) async -> Void = { _ in },
        generatedContentPublicationValidator: @escaping @Sendable (
            ClipboardGeneratedContentPersistencePolicy
        ) async throws -> Void = { _ in }
    ) {
        self.captureProcessor = captureProcessor
        self.generatedContentRecorder = generatedContentRecorder ?? captureProcessor
        self.existingItemCopyRecorder = existingItemCopyRecorder
            ?? (generatedContentRecorder as? any ClipboardExistingItemCopyRecording)
        self.pasteboardWriter = pasteboardWriter
        self.generatedContentCommitHandler = generatedContentCommitHandler
        self.generatedContentPublicationValidator = generatedContentPublicationValidator
    }

    func prepare() async throws {
        try await captureProcessor?.prepare()
    }

    func update(settings: ClipboardSettings) async {
        await captureProcessor?.update(settings: settings)
    }

    func stop() async {
        await captureProcessor?.stop()
    }

    func perform(_ intent: ClipboardWriteIntent) async throws -> ClipboardWriteCoordinatorOutcome {
        try Task.checkCancellation()
        switch intent {
        case .externalPasteboardChange(let candidate):
            guard let captureProcessor else {
                throw ClipboardWriteCoordinatorError.captureProcessorUnavailable
            }
            let outcome = await captureProcessor.process(candidate)
            return .externalPasteboardChange(outcome)

        case .newUserGeneratedContent(let request, let persistence):
            guard let pasteboardWriter else {
                throw ClipboardWriteCoordinatorError.pasteboardWriterUnavailable
            }
            let captureOutcome: ClipboardCaptureOutcome?
            switch persistence {
            case .recordIfEnabled:
                if let generatedContentRecorder {
                    let outcome = try await generatedContentRecorder.recordGeneratedContent(request.item)
                    if case .failed = outcome {
                        throw ClipboardWriteCoordinatorError.persistenceFailed
                    }
                    captureOutcome = outcome
                    if case .stored = outcome {
                        await generatedContentCommitHandler(outcome)
                    } else if case .protected = outcome {
                        await generatedContentCommitHandler(outcome)
                    }
                } else {
                    // Compatibility path for consumers that only provide pasteboard access.
                    // Production user-copy surfaces inject a settings-aware recorder.
                    captureOutcome = nil
                }
            case .doNotRecord:
                captureOutcome = nil
            }
            if Task.isCancelled {
                switch captureOutcome {
                case .some(.stored(_)), .some(.protected(_)):
                    // Persistence is the commit boundary for generated content.
                    // Return the durable outcome so callers can publish their
                    // library notification, but never expose the item on the
                    // pasteboard after cancellation.
                    return .newUserGeneratedContent(captureOutcome)
                case .some(.rejected(_)), .some(.failed), .none:
                    try Task.checkCancellation()
                }
            }
            let publishedItem: ClipboardItem
            if case .some(.protected(_)) = captureOutcome {
                publishedItem = addingPrivacyMarkers(to: request.item)
            } else {
                publishedItem = request.item
            }
            try Task.checkCancellation()
            try await generatedContentPublicationValidator(persistence)
            try Task.checkCancellation()
            try await pasteboardWriter.write(publishedItem, asPlainText: request.asPlainText)
            return .newUserGeneratedContent(captureOutcome)

        case .replayExistingItem(let request):
            guard let pasteboardWriter else {
                throw ClipboardWriteCoordinatorError.pasteboardWriterUnavailable
            }
            try Task.checkCancellation()
            try await pasteboardWriter.write(request.item, asPlainText: request.asPlainText)
            if let existingItemCopyRecorder {
                do {
                    if let outcome = try await existingItemCopyRecorder.recordCopiedItem(request.item) {
                        await generatedContentCommitHandler(outcome)
                    }
                } catch {
                    // The copy already succeeded. A recency failure must not suppress
                    // the subsequent paste or falsely report a failed clipboard write.
                    DisplayPilotLog.clipboard.error("Clipboard copy recency update failed without content disclosure")
                }
            }
            return .replayedExistingItem

        case .internalPasteTransaction(let request):
            guard let pasteboardWriter else {
                throw ClipboardWriteCoordinatorError.pasteboardWriterUnavailable
            }
            try Task.checkCancellation()
            try await pasteboardWriter.write(request.item, asPlainText: request.asPlainText)
            return .completedInternalPasteTransaction
        }
    }

    private func addingPrivacyMarkers(to source: ClipboardItem) -> ClipboardItem {
        var item = source
        var nextRepresentationIndex = (item.representations.map(\.representationIndex).max() ?? -1) + 1
        for typeIdentifier in [ClipboardPasteboardTypes.concealed, ClipboardPasteboardTypes.transient]
        where !item.representations.contains(where: { $0.typeIdentifier == typeIdentifier }) {
            item.representations.append(ClipboardRepresentation(
                representationIndex: nextRepresentationIndex,
                typeIdentifier: typeIdentifier,
                kind: .custom,
                data: Data("1".utf8)
            ))
            nextRepresentationIndex += 1
        }
        return item
    }
}
