import RecorderAI
import RecorderCore
import SwiftUI

struct RecorderTranscriptView: View {
    @ObservedObject var workspace: RecorderWorkspaceStore
    @ObservedObject var ai: RecorderAIStore
    @ObservedObject var editor: RecorderProjectEditorStore
    @ObservedObject var preview: RecorderPreviewStore
    @State var localError: String?
    @State var showsRawTranscript = false
    @State var showsRawRestoreConfirmation = false

    init(workspace: RecorderWorkspaceStore) {
        self.workspace = workspace
        ai = workspace.aiStore
        editor = workspace.editorStore
        preview = workspace.previewStore
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(L10n.string("recorder.ai.title", "Transkript & Kapitel"))
                        .font(.largeTitle.bold())
                    Text(L10n.string(
                        "recorder.ai.subtitle",
                        "Standardmäßig lokal. Cloud-Verarbeitung erfolgt nur nach Providerprüfung und sichtbarer Bestätigung."
                    ))
                    .foregroundStyle(.secondary)
                }

                if let document = editor.document {
                    localProviderCard
                        .disabled(ai.jobState.isRunning)
                    transcriptionCard(document)
                        .disabled(ai.jobState.isRunning)
                    chapterProviderCard
                        .disabled(ai.jobState.isRunning)
                    chapterCard(document)
                        .disabled(ai.jobState.isRunning)
                    jobStatus
                } else {
                    ContentUnavailableView(
                        L10n.string("recorder.ai.noProject", "Kein Projekt geöffnet"),
                        systemImage: "captions.bubble",
                        description: Text(L10n.string("recorder.ai.noProject.detail", "Wähle zuerst ein lokales Aufnahmeprojekt."))
                    )
                    .frame(maxWidth: .infinity, minHeight: 340)
                }
            }
            .padding(30)
            .frame(maxWidth: 980, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .top)
        }
        .task {
            await workspace.openSelectedProject()
            await ai.refresh(project: editor.document, projectURL: editor.selectedProjectURL)
        }
        .confirmationDialog(
            L10n.string("recorder.ai.refinement.restore.title", "Rohfassung wiederherstellen?"),
            isPresented: $showsRawRestoreConfirmation,
            titleVisibility: .visible
        ) {
            Button(L10n.string("recorder.ai.refinement.restore", "Rohfassung wiederherstellen"), role: .destructive) {
                restoreRawTranscript()
            }
            Button(L10n.string("common.cancel", "Abbrechen"), role: .cancel) {}
        } message: {
            Text(L10n.string(
                "recorder.ai.refinement.restore.message",
                "Die bereinigte Fassung wird durch das unveränderte Speech-Ergebnis ersetzt. Rückgängig stellt die bereinigte Fassung wieder her."
            ))
        }
    }

}
