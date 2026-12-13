import RecorderAI
import RecorderCore
import SwiftUI

extension RecorderTranscriptView {
    func canTranscribe(_ document: RecorderProjectDocument) -> Bool {
        guard workspace.canTranscribeOrAnalyze,
              !ai.jobState.isRunning,
              document.manifest.timeline.durationMs > 0,
              hasSelectedAudioSource(in: document)
        else { return false }
        switch ai.settings.transcriptionProvider {
        case .whisperKit:
            return ai.whisperAvailability.isAvailable
        case .appleSpeech:
            return ai.speechAvailability.isAvailable
        case .openAI, .openAICompatible:
            break
        }
        return ai.hasTranscriptionSecret && ai.transcriptionProofIsCurrent &&
            ai.compatibleTranscriptionIsProven && ai.confirmsTranscriptionDisclosure
    }

    func hasAudioSource(
        _ source: TranscriptionInputSource,
        in document: RecorderProjectDocument
    ) -> Bool {
        RecorderTranscriptionInputPolicy.hasAudioSource(source, in: document)
    }

    func hasSelectedAudioSource(in document: RecorderProjectDocument) -> Bool {
        hasAudioSource(ai.inputSource, in: document)
    }

    func canAnalyze(_ document: RecorderProjectDocument) -> Bool {
        guard workspace.canTranscribeOrAnalyze,
              !ai.jobState.isRunning,
              !document.transcript.segments.isEmpty
        else { return false }
        if ai.settings.contentProvider == .appleFoundationModels {
            return ai.foundationModelsAvailability.isAvailable
        }
        return ai.hasContentSecret && ai.contentProofIsCurrent && ai.confirmsContentDisclosure
    }

    func canRefineTranscript(_ document: RecorderProjectDocument) -> Bool {
        workspace.canTranscribeOrAnalyze && workspace.canEditProject &&
            !ai.jobState.isRunning &&
            !document.transcript.segments.isEmpty &&
            ai.foundationModelsAvailability.isAvailable
    }

    func rawDisplaySegment(_ segment: TranscriptSegment) -> TranscriptSegment {
        guard showsRawTranscript, let rawText = segment.rawText else { return segment }
        var displayed = segment
        displayed.text = rawText
        return displayed
    }

    func saveTranscriptSegment(_ updated: TranscriptSegment, original: TranscriptSegment) {
        var auditable = updated
        if updated.text != original.text {
            auditable.rawText = original.rawText ?? original.text
        }
        if updated.text != original.text ||
            updated.startMs != original.startMs ||
            updated.endMs != original.endMs {
            auditable.refinementProvenance = nil
        }
        perform { try editor.updateTranscriptSegment(auditable) }
    }

    func restoreRawTranscript() {
        guard let document = editor.document else { return }
        var restoredAny = false
        let segments = document.transcript.segments.map { segment -> TranscriptSegment in
            guard let rawText = segment.rawText else { return segment }
            var restored = segment
            restored.text = rawText
            restored.rawText = nil
            restored.refinementProvenance = nil
            restoredAny = true
            return restored
        }
        guard restoredAny else { return }
        perform {
            try editor.replaceTranscript(TranscriptDocument(
                schemaVersion: document.transcript.schemaVersion,
                provenance: document.transcript.provenance,
                segments: segments
            ))
            showsRawTranscript = false
        }
    }

    func availabilityTitle(_ availability: LocalProviderAvailability) -> String {
        switch availability.state {
        case .available: L10n.string("recorder.ai.available", "Verfügbar")
        case .modelDownloadRequired: L10n.string("recorder.ai.downloadRequired", "Sprachmodell muss geladen werden")
        case .permissionRequired: L10n.string("recorder.ai.permissionRequired", "Speech-Berechtigung erforderlich")
        case .unsupportedLanguage: L10n.string("recorder.ai.unsupportedLanguage", "Sprache nicht unterstützt")
        case .deviceIneligible: L10n.string("recorder.ai.deviceIneligible", "Auf diesem Mac nicht unterstützt")
        case .featureDisabled: L10n.string("recorder.ai.featureDisabled", "Apple Intelligence ist deaktiviert")
        case .modelNotReady: L10n.string("recorder.ai.modelNotReady", "Modell ist noch nicht bereit")
        case .unavailable: L10n.string("recorder.ai.unavailable", "Nicht verfügbar")
        }
    }

    func addManualTranscriptSegment(_ document: RecorderProjectDocument) {
        let start = editor.playheadMs
        guard let end = manualInsertionEnd(
            startMs: start,
            preferredDurationMs: 5_000,
            projectDurationMs: document.manifest.timeline.durationMs,
            occupied: document.transcript.segments.map { ($0.startMs, $0.endMs) }
        )
        else {
            localError = L10n.string("recorder.ai.manual.overlap", "Am Abspielkopf ist kein freier Transkriptbereich vorhanden.")
            return
        }
        perform {
            try editor.addTranscriptSegment(TranscriptSegment(
                startMs: start,
                endMs: end,
                text: L10n.string("recorder.ai.manual.placeholder", "Neuer Transkripttext")
            ))
        }
    }

    func addManualChapter(_ document: RecorderProjectDocument) {
        let start = editor.playheadMs
        guard let end = manualInsertionEnd(
            startMs: start,
            preferredDurationMs: 30_000,
            projectDurationMs: document.manifest.timeline.durationMs,
            occupied: document.chapters.chapters.map { ($0.startMs, $0.endMs) }
        )
        else {
            localError = L10n.string("recorder.ai.manual.chapterOverlap", "Am Abspielkopf ist kein freier Kapitelbereich vorhanden.")
            return
        }
        perform {
            try editor.addChapter(ChapterMarker(
                startMs: start,
                endMs: end,
                title: L10n.string("recorder.ai.manual.chapterTitle", "Neues Kapitel"),
                summary: ""
            ))
        }
    }

    func manualInsertionEnd(
        startMs: Int64,
        preferredDurationMs: Int64,
        projectDurationMs: Int64,
        occupied: [(startMs: Int64, endMs: Int64)]
    ) -> Int64? {
        guard startMs >= 0, startMs < projectDurationMs,
              !occupied.contains(where: { startMs >= $0.startMs && startMs < $0.endMs })
        else { return nil }
        let nextStart = occupied
            .lazy
            .map(\.startMs)
            .filter { $0 > startMs }
            .min() ?? projectDurationMs
        let endMs = min(projectDurationMs, startMs + preferredDurationMs, nextStart)
        return endMs > startMs ? endMs : nil
    }

    func seek(to timeMs: Int64) {
        editor.setPlayhead(timeMs)
        preview.seek(to: timeMs)
    }

    func perform(_ operation: () throws -> Void) {
        do {
            try operation()
            localError = nil
        } catch {
            localError = PrivacyRedactor.redactSensitiveText(error.localizedDescription)
        }
    }
}
