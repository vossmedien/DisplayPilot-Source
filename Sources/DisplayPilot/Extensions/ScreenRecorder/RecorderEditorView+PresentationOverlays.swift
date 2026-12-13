import RecorderCore
import SwiftUI

extension RecorderEditorView {
    func presentationPresetPanel(_ document: RecorderProjectDocument) -> some View {
        RecorderInspectorCard(
            title: L10n.string("recorder.preset.title", "Darstellungs-Preset"),
            icon: "rectangle.inset.filled.and.person.filled"
        ) {
            Picker(L10n.string("recorder.preset.choose", "Preset"), selection: $editorPresetID) {
                ForEach(settingsStore.settings.recorder.presets) { preset in
                    Text(preset.name).tag(preset.id)
                }
            }
            .accessibilityIdentifier("recorder-preset-picker")
            Button {
                guard let preset = settingsStore.settings.recorder.presets.first(where: { $0.id == editorPresetID }) else {
                    return
                }
                perform {
                    try editor.applyPresentationPreset(preset)
                    settingsStore.updateRecorderSettings { $0.selectedPresetID = preset.id }
                }
            } label: {
                Label(L10n.string("recorder.preset.apply", "Auf Projekt anwenden"), systemImage: "wand.and.stars")
            }
            .accessibilityIdentifier("recorder-preset-apply")
            Text(L10n.string(
                "recorder.preset.editor.detail",
                "Ändert Hintergrund, Rahmen, Webcam, Cursor und Basiszoom gemeinsam. Die Änderung bleibt rückgängig machbar."
            ))
            .font(.caption2)
            .foregroundStyle(.secondary)
        }
    }

    func overlayPanel(_ document: RecorderProjectDocument) -> some View {
        RecorderInspectorCard(
            title: L10n.string("recorder.overlay.title", "Titel & Hinweise"),
            icon: "captions.bubble"
        ) {
            Picker(L10n.string("recorder.overlay.kind", "Typ"), selection: $overlayKind) {
                Text(L10n.string("recorder.overlay.kind.title", "Titel")).tag(RecorderOverlayKind.title)
                Text(L10n.string("recorder.overlay.kind.callout", "Hinweis")).tag(RecorderOverlayKind.callout)
            }
            .pickerStyle(.segmented)
            TextField(
                L10n.string("recorder.overlay.text", "Text"),
                text: $overlayText,
                axis: .vertical
            )
            .lineLimit(2...4)
            LabeledContent(L10n.string("recorder.overlay.start", "Start")) {
                HStack {
                    Text(timecode(editingOverlayID == nil ? editor.playheadMs : overlayStartMs))
                        .monospacedDigit()
                    Button(L10n.string("recorder.overlay.usePlayhead", "Abspielkopf")) {
                        overlayStartMs = editor.playheadMs
                    }
                }
            }
            LabeledContent(L10n.string("recorder.overlay.duration", "Dauer")) {
                Stepper(value: $overlayDurationSeconds, in: 0.5...20, step: 0.5) {
                    Text("\(overlayDurationSeconds, specifier: "%.1f") s").monospacedDigit()
                }
            }
            HStack {
                Button {
                    let startMs = editingOverlayID == nil ? editor.playheadMs : overlayStartMs
                    let durationMs = Int64((overlayDurationSeconds * 1_000).rounded())
                    perform {
                        if let editingOverlayID {
                            try editor.updateOverlay(RecorderOverlayClip(
                                id: editingOverlayID,
                                kind: overlayKind,
                                text: overlayText,
                                startMs: startMs,
                                durationMs: durationMs
                            ))
                        } else {
                            try editor.addOverlay(
                                kind: overlayKind,
                                text: overlayText,
                                startMs: startMs,
                                durationMs: durationMs
                            )
                        }
                        resetOverlayDraft()
                    }
                } label: {
                    Label(
                        editingOverlayID == nil
                            ? L10n.string("recorder.overlay.add", "Hinzufügen")
                            : L10n.string("recorder.overlay.update", "Aktualisieren"),
                        systemImage: editingOverlayID == nil ? "plus" : "checkmark"
                    )
                }
                .disabled(
                    overlayText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                        || (editingOverlayID == nil ? editor.playheadMs : overlayStartMs)
                            + Int64((overlayDurationSeconds * 1_000).rounded()) > document.manifest.timeline.durationMs
                )
                if editingOverlayID != nil {
                    Button(L10n.string("common.cancel", "Abbrechen")) { resetOverlayDraft() }
                }
            }

            ForEach(document.recorderOverlays) { overlay in
                HStack {
                    Button {
                        editingOverlayID = overlay.id
                        overlayKind = overlay.kind
                        overlayText = overlay.text
                        overlayStartMs = overlay.startMs
                        overlayDurationSeconds = Double(overlay.durationMs) / 1_000
                        editor.setPlayhead(overlay.startMs)
                        preview.seek(to: overlay.startMs)
                    } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(overlay.text).lineLimit(1)
                            Text("\(timecode(overlay.startMs)) · \(Double(overlay.durationMs) / 1_000, specifier: "%.1f") s")
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                    }
                    .buttonStyle(.plain)
                    Spacer()
                    Button(role: .destructive) {
                        perform {
                            try editor.removeOverlay(id: overlay.id)
                            if editingOverlayID == overlay.id { resetOverlayDraft() }
                        }
                    } label: {
                        Image(systemName: "trash")
                    }
                }
            }
        }
    }

    private func resetOverlayDraft() {
        editingOverlayID = nil
        overlayText = ""
        overlayDurationSeconds = 3
        overlayStartMs = editor.playheadMs
    }
}
