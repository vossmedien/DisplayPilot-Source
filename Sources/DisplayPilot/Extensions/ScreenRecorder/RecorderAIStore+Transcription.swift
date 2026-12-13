import CryptoKit
import Foundation
import LicenseCore
import RecorderAI
import RecorderCore
@preconcurrency import Speech

extension RecorderAIStore {
    func performTranscription(
        document: RecorderProjectDocument,
        projectURL: URL,
        editor: RecorderProjectEditorStore
    ) async throws {
        let duration = document.manifest.timeline.durationMs
        let selectedInputSource = inputSource
        let uninterruptedRanges = RecorderTranscriptionInputPolicy.uninterruptedAudioRanges(
            selectedInputSource,
            in: document
        )
        let plan = try AudioChunkPlan(
            projectDurationMs: duration,
            uninterruptedRanges: uninterruptedRanges
        )
        let configuration = try transcriptionConfiguration()
        let languageCode = settings.languageCode
        let fingerprint = try inputFingerprint(
            document: document,
            source: selectedInputSource,
            languageCode: languageCode
        )
        let checkpointURL = checkpointURL(
            path: Self.transcriptionCheckpointPath,
            projectURL: projectURL
        )
        let jobID: UUID
        var confirmedThrough: Int64 = 0
        var confirmedSegments: [TranscriptSegment] = []
        if FileManager.default.fileExists(atPath: checkpointURL.path) {
            let placeholder = AnalysisJobCheckpoint(
                jobID: UUID(),
                projectID: document.manifest.projectID,
                provider: configuration.kind,
                model: configuration.model,
                languageCode: languageCode,
                inputSource: selectedInputSource,
                inputFingerprintSHA256: fingerprint,
                configurationFingerprintSHA256: configuration.configurationFingerprint,
                confirmedThroughMs: 0,
                segments: [],
                updatedAt: ISO8601DateFormatter().string(from: Date())
            )
            let loaded = try checkpointStore.load(
                from: checkpointURL,
                expected: AnalysisCheckpointIdentity(checkpoint: placeholder)
            )
            jobID = loaded.jobID
            guard loaded.confirmedThroughMs <= duration,
                  loaded.confirmedThroughMs == 0 || plan.ranges.contains(where: {
                      $0.endMs == loaded.confirmedThroughMs
                  })
            else { throw RecorderAIError.invalidCheckpoint("Checkpoint progress is outside the chunk plan") }
            confirmedThrough = loaded.confirmedThroughMs
            confirmedSegments = loaded.segments
        } else {
            jobID = UUID()
        }

        let chunkWorkspace = try AnalysisAudioChunkWorkspace(
            projectBundleURL: projectURL,
            jobID: jobID
        )
        try chunkWorkspace.prepare()
        defer { try? chunkWorkspace.discardJob() }
        let pending = plan.ranges.enumerated().filter { $0.element.endMs > confirmedThrough }
        for (offset, plannedChunk) in pending.enumerated() {
            try Task.checkCancellation()
            jobState = .transcribing(
                completed: plan.ranges.count - pending.count + offset,
                total: plan.ranges.count
            )
            let range = plannedChunk.element
            let chunkURL = try chunkWorkspace.prepareDestination(chunkIndex: plannedChunk.offset)
            try await chunkExporter.export(
                document: document,
                bundleURL: projectURL,
                range: range,
                source: selectedInputSource,
                destination: chunkURL
            )
            let descriptor = AudioChunkDescriptor(
                range: range,
                fileURL: chunkURL,
                languageCode: languageCode,
                source: selectedInputSource
            )
            let result = try await configuration.provider.transcribe(descriptor)
            let incomingSegments = RecorderTranscriptionInputPolicy.markingLowConfidenceHardCutFragments(
                result.segments,
                in: range,
                languageCode: languageCode,
                hasHardCutStart: range.startMs > 0 && uninterruptedRanges.contains(where: {
                    $0.startMs == range.startMs
                }),
                hasHardCutEnd: range.endMs < duration && uninterruptedRanges.contains(where: {
                    $0.endMs == range.endMs
                })
            )
            confirmedSegments = try Self.mergeTranscript(
                confirmed: confirmedSegments,
                incoming: incomingSegments,
                confirmedThroughMs: confirmedThrough,
                extendingThroughMs: range.endMs
            )
            confirmedThrough = range.endMs
            try checkpointStore.save(AnalysisJobCheckpoint(
                jobID: jobID,
                projectID: document.manifest.projectID,
                provider: configuration.kind,
                model: configuration.model,
                languageCode: languageCode,
                inputSource: selectedInputSource,
                inputFingerprintSHA256: fingerprint,
                configurationFingerprintSHA256: configuration.configurationFingerprint,
                confirmedThroughMs: confirmedThrough,
                segments: confirmedSegments,
                updatedAt: ISO8601DateFormatter().string(from: Date())
            ), to: checkpointURL)
            try? FileManager.default.removeItem(at: chunkURL)
        }
        try Task.checkCancellation()
        guard let currentDocument = editor.document,
              currentDocument.manifest.projectID == document.manifest.projectID,
              try inputFingerprint(
                  document: currentDocument,
                  source: selectedInputSource,
                  languageCode: languageCode
              ) == fingerprint
        else { throw RecorderAIError.checkpointConfigurationMismatch }
        let completeRange = try MillisecondRange(startMs: 0, endMs: duration)
        let provenance = AnalysisProvenance(
            provider: configuration.kind.rawValue,
            model: configuration.model,
            promptVersion: configuration.kind == .whisperKit
                ? "seam-safe-whisperkit-word-timestamps-v3"
                : (configuration.kind == .appleSpeech
                    ? "seam-safe-transcription-context-v3"
                    : "seam-safe-transcription-v2"),
            schemaVersion: 1,
            language: languageCode,
            processedRange: completeRange
        )
        let rawTranscript = TranscriptDocument(
            provenance: provenance,
            segments: confirmedSegments
        )
        try editor.replaceTranscript(rawTranscript)
        try await editor.saveNow()
        try checkpointStore.remove(from: checkpointURL)

        guard let persistedRawTranscript = editor.document?.transcript,
              editor.document?.manifest.projectID == document.manifest.projectID
        else { throw RecorderAIError.checkpointConfigurationMismatch }

        guard (configuration.kind == .appleSpeech || configuration.kind == .whisperKit),
              settings.isTranscriptRefinementEnabled
        else {
            jobState = .completed("Transkript mit \(confirmedSegments.count) zeitcodierten Segmenten gespeichert.")
            return
        }
        guard foundationModelsAvailability.isAvailable else {
            jobState = .completed("Rohtranskript mit \(confirmedSegments.count) zeitcodierten Segmenten gespeichert. Die lokale Bereinigung ist auf diesem Mac derzeit nicht verfügbar.")
            return
        }

        jobState = .refining
        do {
            let result = try await refineTranscript(
                persistedRawTranscript,
                projectDurationMs: duration
            )
            try Task.checkCancellation()
            guard let current = editor.document,
                  current.manifest.projectID == document.manifest.projectID,
                  current.transcript == persistedRawTranscript
            else { throw RecorderAIError.checkpointConfigurationMismatch }
            try editor.replaceTranscript(TranscriptDocument(
                provenance: persistedRawTranscript.provenance,
                segments: result.segments
            ))
            try await editor.saveNow()
            jobState = .completed(Self.refinementCompletionMessage(
                result,
                prefix: "Transkript gespeichert und lokal bereinigt"
            ))
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            jobState = .completed("Rohtranskript mit \(confirmedSegments.count) zeitcodierten Segmenten gespeichert. Die lokale Bereinigung wurde sicher verworfen: \(Self.message(for: error))")
        }
    }

}
