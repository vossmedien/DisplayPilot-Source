import AVKit
import RecorderCore
import SwiftUI

extension RecorderEditorView {
    func inspector(_ document: RecorderProjectDocument) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text(L10n.string("recorder.editor.inspector", "Inspector")).font(.title3.bold())
                selectedClipControls(document)
                if let performance = document.manifest.capturePerformance {
                    capturePerformancePanel(performance)
                }
                presentationPresetPanel(document)
                overlayPanel(document)
                audioPanel(
                    title: L10n.string("recorder.systemAudio", "Systemaudio"),
                    icon: "speaker.wave.2",
                    available: hasTrack(.systemAudio, document: document),
                    gain: $systemGain,
                    muted: $systemMuted,
                    fadeIn: $systemFadeIn,
                    fadeOut: $systemFadeOut,
                    selectionAvailable: editor.selectedClipID(for: .systemAudio) != nil
                ) {
                    try editor.setSystemAudio(
                        gainDecibels: systemGain,
                        isMuted: systemMuted,
                        fadeInMs: systemFadeIn,
                        fadeOutMs: systemFadeOut,
                        clipID: try scopedClipID(for: .systemAudio)
                    )
                }
                audioPanel(
                    title: L10n.string("recorder.microphone", "Mikrofon"),
                    icon: "mic",
                    available: hasTrack(.microphone, document: document),
                    gain: $microphoneGain,
                    muted: $microphoneMuted,
                    fadeIn: $microphoneFadeIn,
                    fadeOut: $microphoneFadeOut,
                    selectionAvailable: editor.selectedClipID(for: .microphone) != nil
                ) {
                    try editor.setMicrophoneAudio(
                        gainDecibels: microphoneGain,
                        isMuted: microphoneMuted,
                        fadeInMs: microphoneFadeIn,
                        fadeOutMs: microphoneFadeOut,
                        clipID: try scopedClipID(for: .microphone)
                    )
                }
                if hasTrack(.webcam, document: document) { webcamPanel }
                if !document.cursorEvents.isEmpty { cursorPanel }
                zoomPanel(document)
            }
            .padding(16)
        }
        .background(.ultraThinMaterial)
    }

    func selectedClipControls(_ document: RecorderProjectDocument) -> some View {
        RecorderInspectorCard(title: L10n.string("recorder.editor.selection", "Auswahl"), icon: "selection.pin.in.out") {
            if let clip = selectedScreenClip() {
                Text("\(timecode(clip.projectStartMs)) – \(timecode(clip.projectEndMs))")
                    .font(.caption.monospacedDigit())
                HStack {
                    Button {
                        perform { try moveSelectedGroup(-1, document: document) }
                    } label: { Label(L10n.string("common.left", "Links"), systemImage: "arrow.left") }
                    Button {
                        perform { try moveSelectedGroup(1, document: document) }
                    } label: { Label(L10n.string("common.right", "Rechts"), systemImage: "arrow.right") }
                }
            } else {
                Text(L10n.string("recorder.editor.selection.none", "Wähle einen Clip in der Timeline aus."))
                    .font(.caption).foregroundStyle(.secondary)
            }
            Divider()
            Picker(L10n.string("recorder.editor.scope", "Änderungen anwenden auf"), selection: $editScope) {
                ForEach(RecorderEditorEditScope.allCases) { scope in
                    Text(scope.title).tag(scope)
                }
            }
            .pickerStyle(.segmented)
            Text(editScope == .selection
                 ? L10n.string(
                    "recorder.editor.scope.selection.detail",
                    "Audio und Webcam werden nur im verknüpften, ausgewählten Timeline-Abschnitt geändert."
                 )
                 : L10n.string(
                    "recorder.editor.scope.track.detail",
                    "Audio und Webcam werden auf alle Clips der jeweiligen Spur angewendet."
                 ))
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
    }

    func capturePerformancePanel(_ performance: RecorderCapturePerformance) -> some View {
        RecorderInspectorCard(
            title: L10n.string("recorder.editor.capturePerformance", "Aufnahmequalität"),
            icon: "gauge.with.dots.needle.50percent"
        ) {
            LabeledContent(L10n.string("recorder.editor.framesObserved", "Bildschirmframes")) {
                Text("\(performance.observedScreenFrames)").monospacedDigit()
            }
            LabeledContent(L10n.string("recorder.editor.framesDropped", "Verworfen")) {
                Text("\(performance.droppedScreenFrames)").monospacedDigit()
            }
            LabeledContent(L10n.string("recorder.editor.dropRate", "Drop-Rate")) {
                Text(String(format: "%.3f %%", performance.droppedScreenFramePercent))
                    .monospacedDigit()
                    .foregroundStyle(performance.droppedScreenFramePercent > 0.1 ? .red : .secondary)
            }
            Text(L10n.string(
                "recorder.editor.capturePerformance.persisted",
                "Diese Zähler stammen aus der Aufnahme-Pipeline und sind im Projektmanifest gespeichert."
            ))
            .font(.caption2)
            .foregroundStyle(.secondary)
        }
    }

    func audioPanel(
        title: String,
        icon: String,
        available: Bool,
        gain: Binding<Double>,
        muted: Binding<Bool>,
        fadeIn: Binding<Int64>,
        fadeOut: Binding<Int64>,
        selectionAvailable: Bool,
        apply: @escaping () throws -> Void
    ) -> some View {
        RecorderInspectorCard(title: title, icon: icon) {
            if available {
                Toggle(L10n.string("common.mute", "Stumm"), isOn: muted)
                LabeledContent("Gain") {
                    HStack {
                        Slider(value: gain, in: -48...12).frame(width: 120)
                        Text("\(gain.wrappedValue, specifier: "%.1f") dB").monospacedDigit().frame(width: 64)
                    }
                }
                LabeledContent(L10n.string("recorder.editor.fadeIn", "Fade-in (ms)")) {
                    TextField("0", value: fadeIn, format: .number).frame(width: 76)
                }
                LabeledContent(L10n.string("recorder.editor.fadeOut", "Fade-out (ms)")) {
                    TextField("0", value: fadeOut, format: .number).frame(width: 76)
                }
                if editScope == .selection, !selectionAvailable {
                    Text(L10n.string(
                        "recorder.editor.scope.noLinkedClip",
                        "Der ausgewählte Abschnitt enthält keinen verknüpften Clip dieser Spur."
                    ))
                    .font(.caption2)
                    .foregroundStyle(.orange)
                }
                Button(L10n.string("common.apply", "Übernehmen")) { perform(apply) }
                    .disabled(editScope == .selection && !selectionAvailable)
            } else {
                Text(L10n.string("recorder.editor.trackMissing", "In dieser Aufnahme nicht vorhanden."))
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    var webcamPanel: some View {
        RecorderInspectorCard(title: L10n.string("recorder.camera", "Webcam"), icon: "web.camera") {
            Toggle(L10n.string("recorder.editor.webcam.visible", "In diesem Bereich sichtbar"), isOn: $webcamVisible)
            valueSlider(L10n.string("recorder.editor.positionX", "Position X"), value: $webcamX, range: 0...1)
            valueSlider(L10n.string("recorder.editor.positionY", "Position Y"), value: $webcamY, range: 0...1)
            valueSlider(L10n.string("recorder.editor.scale", "Größe"), value: $webcamScale, range: 0.2...3)
            valueSlider(L10n.string("recorder.editor.cropTop", "Beschnitt oben"), value: $webcamCropTop, range: 0...0.45)
            valueSlider(L10n.string("recorder.editor.cropLeading", "Beschnitt links"), value: $webcamCropLeading, range: 0...0.45)
            valueSlider(L10n.string("recorder.editor.cropBottom", "Beschnitt unten"), value: $webcamCropBottom, range: 0...0.45)
            valueSlider(L10n.string("recorder.editor.cropTrailing", "Beschnitt rechts"), value: $webcamCropTrailing, range: 0...0.45)
            valueSlider(L10n.string("recorder.editor.opacity", "Deckkraft"), value: $webcamOpacity, range: 0...1)
                .disabled(!webcamVisible)
            if editScope == .selection, editor.selectedClipID(for: .webcam) == nil {
                Text(L10n.string(
                    "recorder.editor.scope.noWebcamClip",
                    "Der ausgewählte Abschnitt enthält keinen verknüpften Webcam-Clip."
                ))
                .font(.caption2)
                .foregroundStyle(.orange)
            }
            Button(L10n.string("common.apply", "Übernehmen")) {
                perform {
                    try editor.setWebcamAppearance(transform: TimelineTransform(
                        positionX: webcamX,
                        positionY: webcamY,
                        scale: webcamScale,
                        cropTop: webcamCropTop,
                        cropLeading: webcamCropLeading,
                        cropBottom: webcamCropBottom,
                        cropTrailing: webcamCropTrailing,
                        opacity: webcamVisible ? webcamOpacity : 0
                    ), clipID: try scopedClipID(for: .webcam))
                }
            }
            .disabled(editScope == .selection && editor.selectedClipID(for: .webcam) == nil)
        }
    }

}
