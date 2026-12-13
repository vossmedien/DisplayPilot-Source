import RecorderAI
import RecorderCore
import SwiftUI

extension RecorderTranscriptView {
    var chapterProviderCard: some View {
        RecorderAICard(title: L10n.string("recorder.ai.analysis", "Kapitelanalyse"), icon: "list.bullet.rectangle") {
            Picker(
                L10n.string("recorder.ai.provider", "Provider"),
                selection: Binding(
                    get: { ai.settings.contentProvider },
                    set: { ai.setContentProvider($0) }
                )
            ) {
                ForEach(RecorderContentProviderChoice.allCases) { provider in
                    Text(provider.title).tag(provider)
                }
            }
            if ai.settings.contentProvider.isCloud {
                HStack {
                    TextField(
                        L10n.string("recorder.ai.endpoint", "Basis-URL"),
                        text: Binding(
                            get: { ai.settings.contentEndpoint },
                            set: { ai.setContentEndpoint($0) }
                        )
                    )
                    TextField(
                        L10n.string("recorder.ai.model", "Modell"),
                        text: Binding(
                            get: { ai.settings.contentModel },
                            set: { ai.setContentModel($0) }
                        )
                    )
                    .frame(width: 230)
                }
                HStack {
                    SecureField(
                        ai.hasContentSecret
                            ? L10n.string("recorder.ai.key.stored", "Schlüssel gespeichert – neuen zum Ersetzen eingeben")
                            : L10n.string("recorder.ai.key", "API-Schlüssel"),
                        text: $ai.contentSecretDraft
                    )
                    Button(L10n.string("recorder.ai.key.save", "In Keychain sichern")) {
                        ai.saveSecret(for: .contentAnalysis)
                    }
                    .disabled(ai.contentSecretDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    if ai.hasContentSecret {
                        Button(L10n.string("recorder.ai.connection.test", "Verbindung prüfen")) {
                            ai.testConnection(for: .contentAnalysis)
                        }
                        Button(role: .destructive) {
                            ai.removeSecret(for: .contentAnalysis)
                        } label: {
                            Image(systemName: "trash")
                        }
                    }
                }
                cloudDisclosure(
                    provider: ai.settings.contentProvider.title,
                    endpoint: ai.settings.contentEndpoint,
                    model: ai.settings.contentModel,
                    data: L10n.string("recorder.ai.disclosure.transcript", "Übertragen werden nur zeitcodierter Transkripttext, Sprache, Projektdauer und der ausgewählte Analysebereich; niemals Rohvideo oder API-Schlüssel."),
                    confirmation: $ai.confirmsContentDisclosure
                )
            } else {
                StatusMessageView(
                    message: L10n.string("recorder.ai.local.analysis", "Lokal ausgewählt: Das Transkript bleibt auf diesem Mac. Vorschläge werden hierarchisch erzeugt und vor dem Speichern gegen die echte Projektdauer geprüft."),
                    style: .info,
                    showsCopyButton: false
                )
            }
            Text(L10n.string(
                "recorder.ai.anthropic.boundary",
                "Anthropic wird ausschließlich für Kapitel, Zusammenfassungen und Inhaltsstruktur angeboten – niemals als Speech-to-Text-Provider."
            ))
            .font(.caption)
            .foregroundStyle(.secondary)
        }
    }

    func chapterCard(_ document: RecorderProjectDocument) -> some View {
        RecorderAICard(title: L10n.string("recorder.ai.chapters", "Kapitelvorschläge & Bearbeitung"), icon: "text.badge.star") {
            HStack {
                Text(L10n.format(
                    "recorder.ai.chapter.count",
                    "%lld Kapitel",
                    Int64(document.chapters.chapters.count)
                ))
                .font(.headline)
                if ai.hasChapterCheckpoint {
                    Label(L10n.string("recorder.ai.resume", "Fortsetzung ab bestätigtem Checkpoint"), systemImage: "arrow.clockwise.circle")
                        .font(.caption)
                        .foregroundStyle(.orange)
                }
                Spacer()
                Button {
                    addManualChapter(document)
                } label: {
                    Label(L10n.string("recorder.ai.chapter.add", "Kapitel manuell"), systemImage: "plus")
                }
                .disabled(!workspace.canEditProject)
                Button {
                    ai.generateChapters(editor: editor)
                } label: {
                    Label(
                        ai.hasChapterCheckpoint
                            ? L10n.string("recorder.ai.chapter.resume", "Analyse fortsetzen")
                            : L10n.string("recorder.ai.chapter.generate", "Kapitel erzeugen"),
                        systemImage: "wand.and.stars"
                    )
                }
                .buttonStyle(.borderedProminent)
                .disabled(!canAnalyze(document))
            }
            if document.chapters.chapters.isEmpty {
                Text(L10n.string("recorder.ai.chapter.empty", "Noch keine Kapitel. Vorschläge sind stets editierbar und können vollständig manuell ersetzt werden."))
                    .foregroundStyle(.secondary)
            } else {
                LazyVStack(spacing: 8) {
                    ForEach(document.chapters.chapters) { chapter in
                        RecorderChapterRow(
                            chapter: chapter,
                            projectDurationMs: document.manifest.timeline.durationMs,
                            isEditable: workspace.canEditProject,
                            canRegenerate: canAnalyze(document),
                            onSeek: { seek(to: chapter.startMs) },
                            onSave: { updated in perform { try editor.updateChapter(updated) } },
                            onRegenerate: {
                                if let range = try? MillisecondRange(
                                    startMs: chapter.startMs,
                                    endMs: chapter.endMs
                                ) {
                                    ai.generateChapters(editor: editor, requestedRange: range)
                                }
                            },
                            onDelete: { perform { try editor.removeChapter(id: chapter.id) } }
                        )
                    }
                }
            }
        }
    }

}
