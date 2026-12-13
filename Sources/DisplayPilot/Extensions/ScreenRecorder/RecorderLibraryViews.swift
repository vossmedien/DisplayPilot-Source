import SwiftUI

struct RecorderLibraryView: View {
    @ObservedObject var store: RecorderWorkspaceStore
    @ObservedObject private var ai: RecorderAIStore
    @ObservedObject private var export: RecorderExportStore
    @State private var projectPendingTrash: RecorderProjectListItem?

    init(store: RecorderWorkspaceStore) {
        self.store = store
        ai = store.aiStore
        export = store.exportStore
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text(L10n.string("recorder.library.title", "Projekte"))
                        .font(.largeTitle.bold())
                    Text(L10n.string("recorder.library.subtitle", "Lokale, wiederherstellbare Recorder-Projekte"))
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button {
                    Task { await store.loadProjectsAndRecovery() }
                } label: {
                    Label(L10n.string("recorder.library.refresh", "Erneut prüfen"), systemImage: "arrow.clockwise")
                }
                .disabled(hasBlockingProjectWork)
                Button(role: .destructive) {
                    projectPendingTrash = store.selectedProject
                } label: {
                    Label(L10n.string("recorder.library.delete", "In Papierkorb"), systemImage: "trash")
                }
                .disabled(store.selectedProject == nil || !store.canMoveProjectToTrash)
                .accessibilityIdentifier("recorder-library-trash")
                Button {
                    store.resetForNewRecording()
                } label: {
                    Label(L10n.string("recorder.library.new", "Neue Aufnahme"), systemImage: "plus")
                }
                .buttonStyle(.borderedProminent)
            }

            if let warning = store.libraryWarningMessage {
                StatusMessageView(message: warning, style: .warning, showsCopyButton: false)
            }
            if let error = store.errorMessage {
                StatusMessageView(message: error, style: .error)
            }
            if ai.jobState.isRunning {
                StatusMessageView(
                    message: L10n.string(
                        "recorder.library.aiJobActive",
                        "Ein laufender KI-Job hält das aktuelle Projekt fest. Brich ihn im Bereich Transkript & Kapitel ab, bevor du wechselst."
                    ),
                    style: .warning,
                    showsCopyButton: false
                )
            } else if export.preventsProjectSwitch {
                StatusMessageView(
                    message: L10n.string(
                        "recorder.library.exportActive",
                        "Ein Export oder seine Wiederherstellung hält das aktuelle Projekt fest. Schließe den Vorgang im Exportbereich ab."
                    ),
                    style: .warning,
                    showsCopyButton: false
                )
            }

            if store.projects.isEmpty {
                ContentUnavailableView(
                    L10n.string("recorder.library.empty", "Noch keine Aufnahmen"),
                    systemImage: "film.stack",
                    description: Text(L10n.string("recorder.library.empty.detail", "Die erste Aufnahme erscheint nach dem Stoppen automatisch hier."))
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List(store.projects, selection: $store.selectedProjectID) { project in
                    HStack(spacing: 12) {
                        Image(systemName: project.recoveryCheckFailed
                            ? "exclamationmark.triangle.fill"
                            : (project.isRecoverable ? "exclamationmark.arrow.triangle.2.circlepath" : "film"))
                            .foregroundStyle(project.recoveryCheckFailed || project.isRecoverable
                                ? Color.orange
                                : Color.accentColor)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(project.title).font(.headline)
                            Text("\(duration(project.durationMs)) · \(project.modifiedAt.formatted(date: .abbreviated, time: .shortened))")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        if project.recoveryCheckFailed {
                            Text(L10n.string("recorder.library.recoveryCheckFailed", "Prüfung erforderlich"))
                                .font(.caption2.weight(.medium))
                                .padding(.horizontal, 7)
                                .padding(.vertical, 3)
                                .background(.orange.opacity(0.15), in: Capsule())
                        } else if project.isRecoverable {
                            Text(L10n.string("recorder.library.recoverable", "Wiederherstellbar"))
                                .font(.caption2.weight(.medium))
                                .padding(.horizontal, 7)
                                .padding(.vertical, 3)
                                .background(.orange.opacity(0.15), in: Capsule())
                        }
                    }
                    .tag(project.id)
                    .padding(.vertical, 5)
                    .contentShape(Rectangle())
                    .onTapGesture(count: 2) {
                        store.selectedProjectID = project.id
                        store.navigate(to: .editor)
                    }
                    .contextMenu {
                        Button(role: .destructive) {
                            projectPendingTrash = project
                        } label: {
                            Label(
                                L10n.string("recorder.library.delete", "In Papierkorb"),
                                systemImage: "trash"
                            )
                        }
                        .disabled(!store.canMoveProjectToTrash)
                    }
                }
                .listStyle(.inset)
                .disabled(hasBlockingProjectWork)
            }
        }
        .padding(30)
        .confirmationDialog(
            L10n.string("recorder.library.delete.title", "Projekt in den Papierkorb bewegen?"),
            isPresented: Binding(
                get: { projectPendingTrash != nil },
                set: { if !$0 { projectPendingTrash = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button(
                L10n.string("recorder.library.delete.confirm", "In Papierkorb bewegen"),
                role: .destructive
            ) {
                guard let project = projectPendingTrash else { return }
                projectPendingTrash = nil
                Task { await store.moveProjectToTrash(projectID: project.id) }
            }
            Button(L10n.string("common.cancel", "Abbrechen"), role: .cancel) {
                projectPendingTrash = nil
            }
        } message: {
            Text(L10n.format(
                "recorder.library.delete.message",
                "„%@“ wird in den macOS-Papierkorb verschoben und kann dort wiederhergestellt werden.",
                projectPendingTrash?.title ?? ""
            ))
        }
    }

    private var hasBlockingProjectWork: Bool {
        ai.jobState.isRunning || export.preventsProjectSwitch || store.isMovingProjectToTrash
    }

    private func duration(_ milliseconds: Int64) -> String {
        let seconds = milliseconds / 1_000
        return String(format: "%02lld:%02lld", seconds / 60, seconds % 60)
    }
}
