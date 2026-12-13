@preconcurrency import AVFoundation
import RecorderCore
import SwiftUI

enum RecorderEditorEditScope: String, CaseIterable, Identifiable {
    case selection
    case entireTrack

    var id: String { rawValue }

    var title: String {
        switch self {
        case .selection: L10n.string("recorder.editor.scope.selection", "Ausgewählter Abschnitt")
        case .entireTrack: L10n.string("recorder.editor.scope.track", "Ganze Spur")
        }
    }
}

struct RecorderEditorView: View {
    @ObservedObject var workspace: RecorderWorkspaceStore
    @ObservedObject var editor: RecorderProjectEditorStore
    @ObservedObject var preview: RecorderPreviewStore
    @ObservedObject var settingsStore: DisplayPilotSettingsStore

    @State var localError: String?
    @State var timelineScale = 80.0
    @State var systemGain = 0.0
    @State var systemMuted = false
    @State var systemFadeIn: Int64 = 0
    @State var systemFadeOut: Int64 = 0
    @State var microphoneGain = 0.0
    @State var microphoneMuted = false
    @State var microphoneFadeIn: Int64 = 0
    @State var microphoneFadeOut: Int64 = 0
    @State var webcamX = 0.82
    @State var webcamY = 0.78
    @State var webcamScale = 1.0
    @State var webcamCropTop = 0.0
    @State var webcamCropLeading = 0.0
    @State var webcamCropBottom = 0.0
    @State var webcamCropTrailing = 0.0
    @State var webcamOpacity = 1.0
    @State var webcamVisible = true
    @State var editScope = RecorderEditorEditScope.selection
    @State var cursorVisible = true
    @State var cursorScale = 1.0
    @State var cursorHaloDiameter = 38.0
    @State var cursorClickHighlight = true
    @State var cursorSmoothed = true
    @State var cursorStyle = "system"
    @State var zoomScale = 1.7
    @State var zoomX = 0.5
    @State var zoomY = 0.5
    @State var editorPresetID: String
    @State var overlayKind = RecorderOverlayKind.title
    @State var overlayText = ""
    @State var overlayDurationSeconds = 3.0
    @State var overlayStartMs: Int64 = 0
    @State var editingOverlayID: UUID?

    init(workspace: RecorderWorkspaceStore) {
        self.workspace = workspace
        editor = workspace.editorStore
        preview = workspace.previewStore
        settingsStore = workspace.settingsStore
        _editorPresetID = State(initialValue: workspace.settingsStore.settings.recorder.selectedPresetID)
    }

    var body: some View {
        Group {
            if let document = editor.document {
                content(document)
            } else {
                ContentUnavailableView(
                    L10n.string("recorder.editor.noProject", "Kein Projekt geöffnet"),
                    systemImage: "timeline.selection",
                    description: Text(L10n.string("recorder.editor.chooseProject", "Wähle ein Projekt in der Bibliothek aus."))
                )
            }
        }
        .task { await workspace.openSelectedProject() }
        .onChange(of: preview.currentTimeMs) { _, value in
            if preview.player.timeControlStatus == .playing { editor.setPlayhead(value) }
        }
    }

}
