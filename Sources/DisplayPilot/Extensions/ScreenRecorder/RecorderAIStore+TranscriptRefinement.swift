import RecorderAI
import RecorderCore

extension RecorderAIStore {
    func startTranscriptRefinement(editor: RecorderProjectEditorStore) {
        guard productAccessProvider(.transcribeOrAnalyze) else {
            jobState = .failed("Die lokale Transkriptbereinigung benötigt eine aktive Recorder-Lizenz.")
            return
        }
        guard !jobState.isRunning,
              foundationModelsAvailability.isAvailable,
              let document = editor.document,
              let projectURL = editor.selectedProjectURL,
              !document.transcript.segments.isEmpty
        else {
            if !foundationModelsAvailability.isAvailable {
                jobState = .failed("Apple Foundation Models ist für diese Sprache auf diesem Mac nicht verfügbar.")
            }
            return
        }
        let sourceTranscript = document.transcript
        jobState = .refining
        activeTask = Task { @MainActor [weak self, weak editor] in
            guard let self, let editor else { return }
            do {
                let result = try await self.refineTranscript(
                    sourceTranscript,
                    projectDurationMs: document.manifest.timeline.durationMs
                )
                try Task.checkCancellation()
                guard let current = editor.document,
                      current.manifest.projectID == document.manifest.projectID,
                      current.transcript == sourceTranscript,
                      editor.selectedProjectURL == projectURL
                else { throw RecorderAIError.checkpointConfigurationMismatch }
                try editor.replaceTranscript(TranscriptDocument(
                    provenance: sourceTranscript.provenance,
                    segments: result.segments
                ))
                try await editor.saveNow()
                self.jobState = .completed(Self.refinementCompletionMessage(
                    result,
                    prefix: "Lokale Bereinigung abgeschlossen"
                ))
            } catch is CancellationError {
                self.jobState = .cancelled("Die lokale Bereinigung wurde abgebrochen; das vorhandene Transkript blieb unverändert.")
            } catch {
                self.jobState = .failed("Die lokale Bereinigung wurde verworfen; das vorhandene Transkript blieb unverändert. \(Self.message(for: error))")
            }
            self.activeTask = nil
        }
    }

    func refineTranscript(
        _ transcript: TranscriptDocument,
        projectDurationMs: Int64
    ) async throws -> TranscriptRefinementResult {
        let inputSegments = transcript.segments.map { segment -> TranscriptSegment in
            guard segment.refinementProvenance?.provider == AIProviderKind.appleFoundationModels.rawValue,
                  let rawText = segment.rawText
            else { return segment }
            var original = segment
            original.text = rawText
            original.refinementProvenance = nil
            return original
        }
        return try await AppleFoundationModelsTranscriptRefinementProvider().refine(
            TranscriptRefinementRequest(
                transcript: inputSegments,
                projectDurationMs: projectDurationMs,
                languageCode: settings.languageCode,
                glossary: settings.resolvedTranscriptGlossary,
                promptSchemaVersion: "conservative-transcript-refinement-v2"
            )
        )
    }

    static func refinementCompletionMessage(
        _ result: TranscriptRefinementResult,
        prefix: String
    ) -> String {
        let guarded = result.guardedSegmentCount > 0
            ? " \(result.guardedSegmentCount) unsichere Modellvorschläge wurden verworfen und nur mit dem lokalen Glossar korrigiert."
            : ""
        return "\(prefix): \(result.revisedSegmentCount) von \(result.segments.count) Segmenten wurden korrigiert.\(guarded) Rohfassung, IDs und Zeitcodes blieben erhalten."
    }
}
