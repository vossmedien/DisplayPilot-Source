import Foundation
import RecorderAI
import RecorderCore

extension RecorderAIStore {
    func startTranscription(editor: RecorderProjectEditorStore) {
        guard productAccessProvider(.transcribeOrAnalyze) else {
            jobState = .failed("Nach Trial-Ablauf bleiben bestehende Transkripte editier- und exportierbar; neue KI-Jobs benötigen eine aktive Lizenz.")
            return
        }
        guard !jobState.isRunning,
              let document = editor.document,
              let projectURL = editor.selectedProjectURL
        else { return }
        if settings.transcriptionProvider.isCloud {
            guard transcriptionProofIsCurrent else {
                jobState = .failed("Vor der Cloud-Transkription muss der aktuelle Endpoint samt Modell erfolgreich geprüft werden.")
                return
            }
            guard confirmsTranscriptionDisclosure else {
                jobState = .failed("Bestätige vor der Übertragung sichtbar Provider, Endpoint, Modell und Audiodaten.")
                return
            }
        }
        jobState = .preparing
        activeTask = Task { @MainActor [weak self, weak editor] in
            guard let self, let editor else { return }
            do {
                try await self.performTranscription(
                    document: document,
                    projectURL: projectURL,
                    editor: editor
                )
            } catch is CancellationError {
                if self.jobState == .refining {
                    self.jobState = .cancelled("Die lokale Bereinigung wurde abgebrochen. Das vollständig gespeicherte Rohtranskript, IDs und Zeitcodes blieben erhalten; ein Checkpoint ist dafür nicht erforderlich.")
                } else {
                    self.jobState = .cancelled("Die Transkription wurde angehalten. Bereits gespeicherte Segmente bleiben erhalten; ein vorhandener Checkpoint kann fortgesetzt werden.")
                }
            } catch {
                self.jobState = .failed(Self.message(for: error))
            }
            self.refreshCheckpointFlags(projectURL: projectURL)
            self.activeTask = nil
        }
    }

    func generateChapters(
        editor: RecorderProjectEditorStore,
        requestedRange: MillisecondRange? = nil
    ) {
        guard productAccessProvider(.transcribeOrAnalyze) else {
            jobState = .failed("Nach Trial-Ablauf bleiben bestehende Kapitel lesbar; neue Analysen benötigen eine aktive Lizenz.")
            return
        }
        guard !jobState.isRunning,
              let document = editor.document,
              let projectURL = editor.selectedProjectURL,
              !document.transcript.segments.isEmpty
        else {
            if editor.document?.transcript.segments.isEmpty == true {
                jobState = .failed("Für Kapitel wird zuerst ein Transkript benötigt.")
            }
            return
        }
        if settings.contentProvider.isCloud {
            guard contentProofIsCurrent else {
                jobState = .failed("Vor der Cloud-Analyse muss der aktuelle Endpoint samt Modell erfolgreich geprüft werden.")
                return
            }
            guard confirmsContentDisclosure else {
                jobState = .failed("Bestätige vor der Übertragung sichtbar Provider, Endpoint, Modell und Transkripttext.")
                return
            }
        }
        jobState = .preparing
        activeTask = Task { @MainActor [weak self, weak editor] in
            guard let self, let editor else { return }
            do {
                try await self.performChapterAnalysis(
                    document: document,
                    projectURL: projectURL,
                    editor: editor,
                    requestedRange: requestedRange
                )
            } catch is CancellationError {
                self.jobState = .cancelled("Die Kapitelanalyse wurde angehalten. Der bestätigte Checkpoint bleibt erhalten.")
            } catch {
                self.jobState = .failed(Self.message(for: error))
            }
            self.refreshCheckpointFlags(projectURL: projectURL)
            self.activeTask = nil
        }
    }

    func cancel() {
        activeTask?.cancel()
    }

    func discardCheckpoints() {
        guard !jobState.isRunning, let inspectedProjectURL else { return }
        do {
            try AnalysisAudioChunkWorkspace.discardAll(in: inspectedProjectURL)
            try checkpointStore.remove(from: checkpointURL(
                path: Self.transcriptionCheckpointPath,
                projectURL: inspectedProjectURL
            ))
            try Self.removeChapterCheckpoint(from: checkpointURL(
                path: Self.chapterCheckpointPath,
                projectURL: inspectedProjectURL
            ))
            refreshCheckpointFlags(projectURL: inspectedProjectURL)
            jobState = .completed("Die KI-Checkpoints und temporären Audioabschnitte wurden verworfen; Projektinhalte blieben unverändert.")
        } catch {
            refreshCheckpointFlags(projectURL: inspectedProjectURL)
            jobState = .failed("Die KI-Zwischenstände konnten nicht sicher verworfen werden. \(Self.message(for: error))")
        }
    }
}
