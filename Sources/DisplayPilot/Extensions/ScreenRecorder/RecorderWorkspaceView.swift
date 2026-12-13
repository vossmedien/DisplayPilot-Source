import SwiftUI
import RecorderCapture

struct RecorderWorkspaceView: View {
    @ObservedObject var store: RecorderWorkspaceStore

    var body: some View {
        HStack(spacing: 0) {
            sidebar
            Divider()
            detail
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(minWidth: 920, minHeight: 620)
        .background(.background)
        .overlay(alignment: .top) {
            if store.sessionState.isCapturing {
                RecorderWorkspaceHUD(store: store)
                    .padding(.top, 12)
            }
        }
        .task { await store.loadProjectsAndRecovery() }
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label("DisplayPilot", systemImage: "record.circle.fill")
                .font(.title3.weight(.semibold))
                .foregroundStyle(.tint)
                .padding(.horizontal, 12)
                .padding(.bottom, 10)

            ForEach(RecorderWorkspaceSection.allCases) { section in
                Button {
                    store.navigate(to: section)
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: section.systemImage)
                            .frame(width: 20)
                        Text(section.title)
                        Spacer()
                    }
                    .contentShape(Rectangle())
                    .padding(.horizontal, 10)
                    .padding(.vertical, 7)
                    .background(
                        store.selectedSection == section ? Color.accentColor.opacity(0.16) : .clear,
                        in: RoundedRectangle(cornerRadius: 7)
                    )
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("recorder-section-\(section.rawValue)")
            }
            Spacer()
            Text(L10n.string("recorder.workspace.local", "Projekte werden lokal gespeichert"))
                .font(.caption2)
                .foregroundStyle(.tertiary)
                .padding(.horizontal, 12)
        }
        .padding(12)
        .frame(width: 210)
        .background(.ultraThinMaterial)
    }

    @ViewBuilder
    private var detail: some View {
        switch store.selectedSection {
        case .library:
            RecorderLibraryView(store: store)
        case .record:
            RecorderSetupView(store: store)
        case .editor:
            RecorderEditorView(workspace: store)
        case .transcript:
            RecorderTranscriptView(workspace: store)
        case .export:
            RecorderExportView(workspace: store)
        case .hub:
            RecorderHubView(workspace: store)
        }
    }
}
