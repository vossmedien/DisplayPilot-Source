import RecorderAI
import RecorderCore
import SwiftUI

extension RecorderTranscriptView {
    func transcriptionCard(_ document: RecorderProjectDocument) -> some View {
        RecorderAICard(title: L10n.string("recorder.ai.transcription", "Transkription"), icon: "captions.bubble") {
            Picker(
                L10n.string("recorder.ai.provider", "Provider"),
                selection: Binding(
                    get: { ai.settings.transcriptionProvider },
                    set: { ai.setTranscriptionProvider($0) }
                )
            ) {
                ForEach(RecorderTranscriptionProviderChoice.allCases) { provider in
                    Text(provider.title).tag(provider)
                }
            }

            HStack {
                Picker(
                    L10n.string("recorder.ai.source", "Audioquelle"),
                    selection: Binding(
                        get: { ai.inputSource },
                        set: { ai.setInputSource($0) }
                    )
                ) {
                    Text(L10n.string("recorder.ai.source.microphone", "Mikrofon"))
                        .tag(TranscriptionInputSource.microphone)
                        .disabled(!hasAudioSource(.microphone, in: document))
                    Text(L10n.string("recorder.ai.source.system", "Systemton"))
                        .tag(TranscriptionInputSource.systemAudio)
                        .disabled(!hasAudioSource(.systemAudio, in: document))
                    Text(L10n.string("recorder.ai.source.mix", "Finaler Exportmix"))
                        .tag(TranscriptionInputSource.exportMix)
                        .disabled(!hasAudioSource(.exportMix, in: document))
                }
                TextField(
                    L10n.string("recorder.ai.language", "Sprache"),
                    text: Binding(
                        get: { ai.settings.languageCode },
                        set: { ai.setLanguageCode($0) }
                    )
                )
                .frame(width: 120)
            }

            if !hasSelectedAudioSource(in: document) {
                StatusMessageView(
                    message: L10n.string(
                        "recorder.ai.source.unavailable",
                        "Die gewählte Audioquelle ist in diesem Projekt nicht vorhanden. Wähle eine verfügbare Spur oder nimm ein Projekt mit Audio auf."
                    ),
                    style: .warning,
                    showsCopyButton: false
                )
            }

            if ai.settings.transcriptionProvider.isCloud {
                remoteTranscriptionConfiguration
            } else {
                StatusMessageView(
                    message: L10n.string("recorder.ai.local.noTransfer", "Lokal ausgewählt: Audiodaten verlassen diesen Mac nicht."),
                    style: .info,
                    showsCopyButton: false
                )
                VStack(alignment: .leading, spacing: 8) {
                    Toggle(
                        L10n.string("recorder.ai.refinement.automatic", "Lokales Rohtranskript anschließend bereinigen"),
                        isOn: Binding(
                            get: { ai.settings.isTranscriptRefinementEnabled },
                            set: { ai.setTranscriptRefinementEnabled($0) }
                        )
                    )
                    TextField(
                        L10n.string("recorder.ai.refinement.glossary", "Eigennamen & Fachbegriffe (optional, durch Kommas getrennt)"),
                        text: Binding(
                            get: { ai.settings.resolvedTranscriptGlossary },
                            set: { ai.setTranscriptGlossary($0) }
                        )
                    )
                    Text(L10n.string(
                        "recorder.ai.refinement.detail",
                        "Eigennamen und Fachbegriffe werden lokal kanonisiert. WhisperKit erzeugt das präzise Rohtranskript samt Wortzeitstempeln; beim schnellen Apple-Fallback steuern dieselben Begriffe die Erkennung. Apple Foundation Models darf danach nur konservativ offensichtliche Restfehler korrigieren und markiert unsichere Fragmente als [unverständlich]. IDs und Zeitcodes bleiben gesperrt; die Rohfassung bleibt im Projekt."
                    ))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }
                .disabled(ai.settings.transcriptionProvider.isCloud)
            }

            HStack {
                if ai.hasTranscriptionCheckpoint {
                    Label(L10n.string("recorder.ai.resume", "Fortsetzung ab bestätigtem Checkpoint"), systemImage: "arrow.clockwise.circle")
                        .font(.caption)
                        .foregroundStyle(.orange)
                }
                Spacer()
                Button {
                    ai.startTranscription(editor: editor)
                } label: {
                    Label(
                        ai.hasTranscriptionCheckpoint
                            ? L10n.string("recorder.ai.resume.action", "Transkription fortsetzen")
                            : L10n.string("recorder.ai.start", "Transkribieren"),
                        systemImage: "waveform.badge.mic"
                    )
                }
                .buttonStyle(.borderedProminent)
                .disabled(!canTranscribe(document))
            }

            Divider()
            HStack {
                Text(L10n.format(
                    "recorder.ai.transcript.count",
                    "%lld zeitcodierte Segmente",
                    Int64(document.transcript.segments.count)
                ))
                .font(.headline)
                Button {
                    perform { try editor.undo() }
                } label: {
                    Label(L10n.string("common.undo", "Rückgängig"), systemImage: "arrow.uturn.backward")
                }
                .disabled(!workspace.canEditProject || !editor.canUndo)
                Button {
                    perform { try editor.redo() }
                } label: {
                    Label(L10n.string("common.redo", "Wiederholen"), systemImage: "arrow.uturn.forward")
                }
                .disabled(!workspace.canEditProject || !editor.canRedo)
                Spacer()
                if !document.transcript.segments.isEmpty {
                    Button {
                        ai.startTranscriptRefinement(editor: editor)
                    } label: {
                        Label(
                            document.transcript.segments.contains(where: { $0.refinementProvenance != nil })
                                ? L10n.string("recorder.ai.refinement.repeat", "Erneut lokal bereinigen")
                                : L10n.string("recorder.ai.refinement.start", "Lokal bereinigen"),
                            systemImage: "wand.and.sparkles"
                        )
                    }
                    .disabled(!canRefineTranscript(document))
                    .help(L10n.string(
                        "recorder.ai.refinement.help",
                        "Korrigiert Text lokal und konservativ; Rohfassung und Zeitcodes bleiben erhalten."
                    ))
                }
                Button {
                    addManualTranscriptSegment(document)
                } label: {
                    Label(L10n.string("recorder.ai.transcript.add", "Segment manuell"), systemImage: "plus")
                }
                .disabled(!workspace.canEditProject)
            }
            if document.transcript.segments.contains(where: { $0.rawText != nil }) {
                let refinedCount = document.transcript.segments.filter {
                    $0.refinementProvenance != nil
                }.count
                VStack(alignment: .leading, spacing: 7) {
                    HStack {
                        Label(
                            refinedCount > 0
                                ? L10n.format(
                                    "recorder.ai.refinement.provenance",
                                    "%lld Segmente lokal bereinigt · Rohfassung gespeichert",
                                    Int64(refinedCount)
                                )
                                : L10n.string(
                                    "recorder.ai.refinement.rawSaved",
                                    "Rohfassung für Änderungen gespeichert"
                                ),
                            systemImage: "checkmark.shield"
                        )
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.green)
                        Spacer()
                        Toggle(
                            L10n.string("recorder.ai.refinement.showRaw", "Rohfassung anzeigen"),
                            isOn: $showsRawTranscript
                        )
                        .toggleStyle(.switch)
                        .controlSize(.small)
                        Button(L10n.string("recorder.ai.refinement.restore", "Rohfassung wiederherstellen")) {
                            showsRawRestoreConfirmation = true
                        }
                        .disabled(!workspace.canEditProject)
                    }
                    Text(L10n.string(
                        "recorder.ai.refinement.lockedTiming",
                        "Bereinigung und Rohfassung verwenden dieselben Segment-IDs und Zeitcodes. Die Rohansicht ist schreibgeschützt."
                    ))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }
                .padding(10)
                .background(.green.opacity(0.08), in: RoundedRectangle(cornerRadius: 8))
            }
            if document.transcript.segments.isEmpty {
                Text(L10n.string("recorder.ai.transcript.empty", "Noch kein Transkript. Du kannst lokal transkribieren oder Segmente manuell anlegen."))
                    .foregroundStyle(.secondary)
            } else {
                LazyVStack(spacing: 8) {
                    ForEach(document.transcript.segments) { segment in
                        let displayedSegment = rawDisplaySegment(segment)
                        RecorderTranscriptSegmentRow(
                            segment: displayedSegment,
                            projectDurationMs: document.manifest.timeline.durationMs,
                            isEditable: workspace.canEditProject && !showsRawTranscript,
                            onSeek: { seek(to: segment.startMs) },
                            onSave: { updated in saveTranscriptSegment(updated, original: segment) },
                            onDelete: { perform { try editor.removeTranscriptSegment(id: segment.id) } }
                        )
                    }
                }
            }
        }
    }

}
