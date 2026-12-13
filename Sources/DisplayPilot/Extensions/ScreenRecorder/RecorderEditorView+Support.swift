import AVKit
import RecorderCore
import SwiftUI

extension RecorderEditorView {
    func valueSlider(_ title: String, value: Binding<Double>, range: ClosedRange<Double>) -> some View {
        LabeledContent(title) {
            HStack {
                Slider(value: value, in: range).frame(width: 115)
                Text("\(value.wrappedValue, specifier: "%.2f")").monospacedDigit().frame(width: 42)
            }
        }
    }

    var statusTitle: String {
        if editor.isSaving { return L10n.string("recorder.editor.saving", "Wird gesichert …") }
        if case .failed = editor.status {
            return L10n.string("recorder.editor.saveFailed", "Speichern fehlgeschlagen")
        }
        if editor.isDirty { return L10n.string("recorder.editor.unsaved", "Ungesicherte Änderungen · Autosave aktiv") }
        switch editor.status {
        case .saving: return L10n.string("recorder.editor.saving", "Wird gesichert …")
        case .failed: return L10n.string("recorder.editor.saveFailed", "Speichern fehlgeschlagen")
        case .recoveryRequired: return L10n.string("recorder.editor.recovery", "Wiederherstellbares Projekt")
        default: return L10n.string("recorder.editor.saved", "Gesichert")
        }
    }

    func selectedScreenClip() -> TimelineClip? {
        editor.selectedClip(for: .screen)
    }

    func rippleDeleteSelection() throws {
        guard let range = editor.selection.timeRange else { return }
        try editor.rippleDelete(range)
        editor.clearSelection()
    }

    func moveSelectedGroup(_ direction: Int, document: RecorderProjectDocument) throws {
        guard let clip = selectedScreenClip(), let group = clip.linkedGroupID,
              let screen = document.manifest.timeline.tracks.first(where: { $0.type == .screen })
        else { return }
        var groups = screen.clips.compactMap(\.linkedGroupID)
        guard let index = groups.firstIndex(of: group) else { return }
        let target = index + direction
        guard groups.indices.contains(target) else { return }
        groups.swapAt(index, target)
        try editor.reorderLinkedGroups(groups)
    }

    func hasTrack(_ type: TimelineTrackType, document: RecorderProjectDocument) -> Bool {
        document.manifest.timeline.tracks.contains { $0.type == type && !$0.clips.isEmpty }
    }

    func scopedClipID(for trackType: TimelineTrackType) throws -> UUID? {
        guard editScope == .selection else { return nil }
        guard let clipID = editor.selectedClipID(for: trackType) else {
            throw RecorderProjectEditorStoreError.invalidEditorValue
        }
        return clipID
    }

    func synchronizeInspector(with document: RecorderProjectDocument) {
        if let presetID = RecorderPresentationService.presetID(in: document),
           settingsStore.settings.recorder.presets.contains(where: { $0.id == presetID }) {
            editorPresetID = presetID
        }
        if let track = document.manifest.timeline.tracks.first(where: { $0.type == .systemAudio }),
           let clip = inspectorClip(in: track) {
            systemGain = clip.audio.gainDecibels
            systemMuted = editScope == .entireTrack ? track.isMuted : clip.audio.isMuted
            systemFadeIn = clip.audio.fadeInMs
            systemFadeOut = clip.audio.fadeOutMs
        }
        if let track = document.manifest.timeline.tracks.first(where: { $0.type == .microphone }),
           let clip = inspectorClip(in: track) {
            microphoneGain = clip.audio.gainDecibels
            microphoneMuted = editScope == .entireTrack ? track.isMuted : clip.audio.isMuted
            microphoneFadeIn = clip.audio.fadeInMs
            microphoneFadeOut = clip.audio.fadeOutMs
        }
        if let track = document.manifest.timeline.tracks.first(where: { $0.type == .webcam }),
           let clip = inspectorClip(in: track) {
            webcamX = clip.transform.positionX
            webcamY = clip.transform.positionY
            webcamScale = clip.transform.scale
            webcamCropTop = clip.transform.cropTop
            webcamCropLeading = clip.transform.cropLeading
            webcamCropBottom = clip.transform.cropBottom
            webcamCropTrailing = clip.transform.cropTrailing
            webcamVisible = clip.transform.opacity > 0
            webcamOpacity = clip.transform.opacity > 0 ? clip.transform.opacity : 1
        }
        if let track = document.manifest.timeline.tracks.first(where: { $0.type == .cursorEvents }) {
            let presentation = RecorderCursorPresentation(metadata: track.metadata)
            cursorVisible = presentation.isVisible
            cursorScale = presentation.scale
            cursorHaloDiameter = presentation.haloDiameter
            cursorClickHighlight = presentation.showsClickHighlight
            cursorSmoothed = presentation.isSmoothed
            cursorStyle = switch presentation.style {
            case "contrast", "high-contrast": "contrast"
            case "training": "training"
            default: "system"
            }
        }
    }

    func inspectorClip(in track: TimelineTrack) -> TimelineClip? {
        if editScope == .selection,
           let selectedID = editor.selectedClipID(for: track.type) {
            return track.clips.first { $0.id == selectedID }
        }
        return editScope == .entireTrack ? track.clips.first : nil
    }

    func perform(_ operation: () throws -> Void) {
        do {
            try operation()
            localError = nil
        } catch RecorderCoreError.invalidEdit(let reason)
            where reason == "transcript segment crosses separated reordered clips" ||
            reason == "chapter crosses separated reordered clips" {
            localError = L10n.string(
                "recorder.editor.reorderCrossingContent",
                "Die Auswahl kann nicht getrennt verschoben werden, weil ein Transkriptsegment oder Kapitel mehrere dieser Abschnitte überspannt. Passe den Zeitbereich zuerst an."
            )
        } catch {
            localError = PrivacyRedactor.redactSensitiveText(error.localizedDescription)
        }
    }

    func timecode(_ milliseconds: Int64) -> String {
        let totalSeconds = max(milliseconds, 0) / 1_000
        return String(format: "%02lld:%02lld", totalSeconds / 60, totalSeconds % 60)
    }

    func icon(_ type: TimelineTrackType) -> String {
        switch type {
        case .screen: "display"
        case .webcam: "web.camera"
        case .systemAudio: "speaker.wave.2"
        case .microphone: "mic"
        case .cursorEvents: "cursorarrow.motionlines"
        default: "rectangle.stack"
        }
    }

    func color(_ type: TimelineTrackType) -> Color {
        switch type {
        case .screen: .blue.opacity(0.72)
        case .webcam: .purple.opacity(0.72)
        case .systemAudio: .green.opacity(0.72)
        case .microphone: .orange.opacity(0.78)
        default: .gray.opacity(0.72)
        }
    }
}

struct RecorderInspectorCard<Content: View>: View {
    var title: String
    var icon: String
    let content: Content

    init(title: String, icon: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self.icon = icon
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            Label(title, systemImage: icon).font(.headline)
            content
        }
        .padding(12)
        .background(.background.opacity(0.72), in: RoundedRectangle(cornerRadius: 9))
        .overlay { RoundedRectangle(cornerRadius: 9).stroke(.quaternary) }
    }
}
