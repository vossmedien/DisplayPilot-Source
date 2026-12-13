import AVKit
import RecorderCore
import SwiftUI

extension RecorderEditorView {
    var cursorPanel: some View {
        RecorderInspectorCard(title: L10n.string("recorder.editor.cursor", "Cursor & Klicks"), icon: "cursorarrow.motionlines") {
            Toggle(L10n.string("recorder.editor.cursor.visible", "Cursor anzeigen"), isOn: $cursorVisible)
            Toggle(L10n.string("recorder.editor.cursor.clicks", "Klickimpulse"), isOn: $cursorClickHighlight)
            Toggle(L10n.string("recorder.editor.cursor.smoothing", "Cursorbewegung glätten"), isOn: $cursorSmoothed)
            valueSlider(L10n.string("recorder.editor.cursor.scale", "Cursorgröße"), value: $cursorScale, range: 0.25...4)
            valueSlider(L10n.string("recorder.editor.cursor.halo", "Halo-Größe"), value: $cursorHaloDiameter, range: 8...160)
            Picker(L10n.string("recorder.editor.cursor.style", "Stil"), selection: $cursorStyle) {
                Text(L10n.string("recorder.editor.cursor.system", "System")).tag("system")
                Text(L10n.string("recorder.editor.cursor.contrast", "Kontrast")).tag("contrast")
                Text(L10n.string("recorder.editor.cursor.training", "Schulung")).tag("training")
            }
            Button(L10n.string("common.apply", "Übernehmen")) {
                perform {
                    try editor.setCursorPresentation(RecorderCursorPresentation(
                        isVisible: cursorVisible,
                        scale: cursorScale,
                        haloDiameter: cursorHaloDiameter,
                        showsClickHighlight: cursorClickHighlight,
                        isSmoothed: cursorSmoothed,
                        style: cursorStyle
                    ))
                }
            }
        }
    }

    func zoomPanel(_ document: RecorderProjectDocument) -> some View {
        RecorderInspectorCard(title: L10n.string("recorder.editor.zoom", "Zoom-Keyframes"), icon: "plus.magnifyingglass") {
            valueSlider(L10n.string("recorder.editor.zoom.scale", "Zoom"), value: $zoomScale, range: 1...4)
            valueSlider(L10n.string("recorder.editor.zoom.focusX", "Fokus X"), value: $zoomX, range: 0...1)
            valueSlider(L10n.string("recorder.editor.zoom.focusY", "Fokus Y"), value: $zoomY, range: 0...1)
            Button {
                perform {
                    try editor.addManualZoomKeyframe(
                        timeMs: editor.playheadMs,
                        scale: zoomScale,
                        focusX: zoomX,
                        focusY: zoomY
                    )
                }
            } label: {
                Label(L10n.string("recorder.editor.zoom.add", "Am Abspielkopf hinzufügen"), systemImage: "plus")
            }
            Button {
                perform {
                    _ = try editor.generateRuleBasedZoomSuggestions()
                }
            } label: {
                Label(
                    L10n.string("recorder.editor.zoom.suggest", "Aus Klicks vorschlagen"),
                    systemImage: "wand.and.stars"
                )
            }
            .disabled(!document.cursorEvents.contains {
                $0.type == .primaryClick || $0.type == .secondaryClick
            })
            ForEach(document.zoomKeyframes) { keyframe in
                HStack {
                    VStack(alignment: .leading) {
                        Text("\(timecode(keyframe.timeMs)) · \(keyframe.scale, specifier: "%.1f")×")
                            .font(.caption.monospacedDigit())
                        if keyframe.isSuggested {
                            Text(keyframe.isAccepted
                                 ? L10n.string("recorder.editor.zoom.accepted", "Vorschlag angenommen")
                                 : L10n.string("recorder.editor.zoom.pending", "Vorschlag offen"))
                                .font(.caption2).foregroundStyle(.secondary)
                        }
                    }
                    Spacer()
                    if keyframe.isSuggested && !keyframe.isAccepted {
                        Button { perform { try editor.acceptAIZoomSuggestion(id: keyframe.id) } } label: {
                            Image(systemName: "checkmark")
                        }
                        Button(role: .destructive) { perform { try editor.rejectAIZoomSuggestion(id: keyframe.id) } } label: {
                            Image(systemName: "xmark")
                        }
                    } else {
                        Button(role: .destructive) { perform { try editor.removeZoomKeyframe(id: keyframe.id) } } label: {
                            Image(systemName: "trash")
                        }
                    }
                }
            }
        }
    }

}
