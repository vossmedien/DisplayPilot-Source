import RecorderCore
import SwiftUI

extension RecorderEditorView {
    func content(_ document: RecorderProjectDocument) -> some View {
        HSplitView {
            VStack(spacing: 0) {
                header(document)
                Divider()
                previewArea(document)
                Divider()
                timeline(document)
            }
            .frame(minWidth: 650)

            inspector(document)
                .frame(minWidth: 275, idealWidth: 310, maxWidth: 360)
                .disabled(!workspace.canEditProject)
        }
        .onAppear { synchronizeInspector(with: document) }
        .onChange(of: editor.selection) { _, _ in
            if let current = editor.document { synchronizeInspector(with: current) }
        }
        .onChange(of: editScope) { _, _ in
            if let current = editor.document { synchronizeInspector(with: current) }
        }
        .onChange(of: editor.selectedProjectURL) { _, _ in
            if let current = editor.document { synchronizeInspector(with: current) }
        }
        .onChange(of: document.recovery.autosaveSequence) { _, _ in
            if let current = editor.document { synchronizeInspector(with: current) }
        }
    }

    func header(_ document: RecorderProjectDocument) -> some View {
        VStack(spacing: 8) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(workspace.selectedProject?.title ?? L10n.string("recorder.editor.title", "Editor"))
                        .font(.title2.bold())
                    Text(statusTitle)
                        .font(.caption)
                        .foregroundStyle(editor.isDirty ? .orange : .secondary)
                }
                Spacer()
                Button { perform { try editor.undo() } } label: {
                    Label(L10n.string("common.undo", "Rückgängig"), systemImage: "arrow.uturn.backward")
                }
                .keyboardShortcut("z", modifiers: .command)
                .disabled(!editor.canUndo || !workspace.canEditProject)
                Button { perform { try editor.redo() } } label: {
                    Label(L10n.string("common.redo", "Wiederholen"), systemImage: "arrow.uturn.forward")
                }
                .keyboardShortcut("z", modifiers: [.command, .shift])
                .disabled(!editor.canRedo || !workspace.canEditProject)
                Button {
                    saveProject()
                } label: {
                    Label(L10n.string("common.save", "Sichern"), systemImage: "square.and.arrow.down")
                }
                .keyboardShortcut("s", modifiers: .command)
                .disabled(!editor.isDirty || editor.isSaving || !workspace.canEditProject)
            }
            if !workspace.allows(.editProject) {
                StatusMessageView(
                    message: L10n.string(
                        "recorder.license.editorReadOnly",
                        "Dieses Projekt bleibt les- und exportierbar. Änderungen benötigen nach Trial-Ablauf eine aktive Lizenz."
                    ),
                    style: .warning,
                    showsCopyButton: false
                )
            } else if workspace.selectedProjectRequiresRecoveryReview {
                StatusMessageView(
                    message: L10n.string(
                        "recorder.library.recoveryCheckFailed.detail",
                        "DisplayPilot konnte neuere Recovery-Segmente nicht sicher mit diesem Projekt abgleichen. Der letzte bestätigte Stand bleibt les- und exportierbar; Bearbeiten ist bis zu einer erfolgreichen erneuten Prüfung deaktiviert."
                    ),
                    style: .warning,
                    showsCopyButton: false
                )
            }
            if let notice = editor.recoveryNotice {
                HStack {
                    Image(systemName: "exclamationmark.arrow.triangle.2.circlepath").foregroundStyle(.orange)
                    Text(notice.message).font(.caption)
                    Spacer()
                    Button(L10n.string("recorder.recovery.accept", "Als wiederhergestellt markieren")) {
                        perform { try editor.markRecoveryRestored() }
                    }
                    .disabled(!workspace.canEditProject)
                }
                .padding(9)
                .background(.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 8))
            }
            if let errorMessage = localError ?? editor.lastErrorMessage {
                StatusMessageView(message: errorMessage, style: .error)
            }
            if let workspaceError = workspace.errorMessage {
                StatusMessageView(message: workspaceError, style: .error)
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 12)
    }

    func previewArea(_ document: RecorderProjectDocument) -> some View {
        VStack(spacing: 8) {
            ZStack {
                Color.black
                if preview.isLoading {
                    ProgressView().controlSize(.large).tint(.white)
                } else if let message = preview.errorMessage {
                    ContentUnavailableView(
                        L10n.string("recorder.preview.failed", "Vorschau nicht verfügbar"),
                        systemImage: "exclamationmark.triangle",
                        description: Text(message)
                    )
                    .foregroundStyle(.white)
                } else {
                    RecorderPreviewPlayerView(player: preview.player)
                        .accessibilityLabel(L10n.string(
                            "recorder.preview.accessibility",
                            "Videovorschau"
                        ))
                }
            }
            .aspectRatio(16 / 9, contentMode: .fit)
            .frame(maxHeight: 380)
            .clipShape(RoundedRectangle(cornerRadius: 8))

            HStack(spacing: 10) {
                Button { preview.togglePlayback() } label: {
                    Image(systemName: preview.player.timeControlStatus == .playing ? "pause.fill" : "play.fill")
                }
                .keyboardShortcut(.space, modifiers: [])
                Text(timecode(editor.playheadMs)).monospacedDigit().frame(width: 74)
                Slider(
                    value: Binding(
                        get: { Double(editor.playheadMs) },
                        set: {
                            editor.setPlayhead(Int64($0.rounded()))
                            preview.seek(to: editor.playheadMs)
                        }
                    ),
                    in: 0...Double(max(document.manifest.timeline.durationMs, 1))
                )
                .accessibilityIdentifier("recorder-editor-playhead")
                Text(timecode(document.manifest.timeline.durationMs)).monospacedDigit().frame(width: 74)
                Button {
                    perform { try editor.splitAtPlayhead() }
                } label: {
                    Label(L10n.string("recorder.editor.split", "Teilen"), systemImage: "scissors")
                }
                .keyboardShortcut("b", modifiers: .command)
                .disabled(!workspace.canEditProject)
                Button(role: .destructive) {
                    perform { try rippleDeleteSelection() }
                } label: {
                    Label(L10n.string("recorder.editor.rippleDelete", "Ripple löschen"), systemImage: "delete.left")
                }
                .disabled(editor.selection.timeRange == nil || !workspace.canEditProject)
            }
        }
        .padding(14)
    }

    private func saveProject() {
        Task {
            do {
                try await editor.saveNow()
                localError = nil
            } catch {
                localError = PrivacyRedactor.redactSensitiveText(error.localizedDescription)
            }
        }
    }

}
