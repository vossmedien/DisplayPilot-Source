import RecorderCore
import SwiftUI

extension RecorderExportView {
    func webVTTCard(document: RecorderProjectDocument) -> some View {
        RecorderExportCard(
            title: L10n.string("recorder.export.vtt.title", "Untertitel & Kapitel als WebVTT"),
            icon: "captions.bubble"
        ) {
            Text(L10n.string(
                "recorder.export.vtt.detail",
                "Eigenständige, editierbare Sidecar-Dateien für Videoplayer, Lernplattformen und weitere Veröffentlichungswege."
            ))
            .font(.caption)
            .foregroundStyle(.secondary)
            HStack {
                Button {
                    Task {
                        await export.exportWebVTT(
                            track: .captions,
                            document: document,
                            suggestedName: workspace.selectedProject?.title ?? export.title
                        )
                    }
                } label: {
                    Label(
                        L10n.string("recorder.export.vtt.captions", "Untertitel exportieren …"),
                        systemImage: "captions.bubble"
                    )
                }
                .disabled(!export.canStartExport || document.transcript.segments.isEmpty)
                .accessibilityIdentifier("recorder-export-captions-vtt")

                Button {
                    Task {
                        await export.exportWebVTT(
                            track: .chapters,
                            document: document,
                            suggestedName: workspace.selectedProject?.title ?? export.title
                        )
                    }
                } label: {
                    Label(
                        L10n.string("recorder.export.vtt.chapters", "Kapitel exportieren …"),
                        systemImage: "list.bullet.rectangle"
                    )
                }
                .disabled(!export.canStartExport || document.chapters.chapters.isEmpty)
                .accessibilityIdentifier("recorder-export-chapters-vtt")
                Spacer()
            }
        }
    }
}
