import SwiftUI

extension WindowLayoutSettingsSection {
    var header: some View {
        HStack(alignment: .firstTextBaseline) {
            SectionHeader(
                title: L10n.string("windows.layouts.title", "Fensterlayouts"),
                systemImage: "rectangle.on.rectangle"
            )

            Spacer()

            if windowLayoutStore.isWorking {
                ProgressView()
                    .controlSize(.small)
            }

            Button {
                importLayouts()
            } label: {
                Label(L10n.string("windows.layout.import", "Importieren"), systemImage: "square.and.arrow.down")
            }
            .buttonStyle(.glass)
            .disabled(windowLayoutStore.isWorking)
            .help(L10n.string("windows.layout.import.help", "Fensterlayouts aus einer JSON-Datei importieren."))

            Button {
                exportLayouts()
            } label: {
                Label(L10n.string("windows.layout.export", "Exportieren"), systemImage: "square.and.arrow.up")
            }
            .buttonStyle(.glass)
            .disabled(windowLayoutStore.snapshots.isEmpty || windowLayoutStore.isWorking)
            .help(L10n.string("windows.layout.export.help", "Gespeicherte Fensterlayouts als JSON-Datei sichern."))

            if windowLayoutStore.canPerformWindowLayoutActions {
                Button {
                    windowLayoutStore.captureNewLayout(displaySnapshot: displayStore.snapshot)
                } label: {
                    Label(L10n.string("windows.layout.save", "Fensterlayout speichern"), systemImage: "plus")
                }
                .buttonStyle(.glass)
                .disabled(windowLayoutStore.isWorking)
            }
        }
    }

    @ViewBuilder
    var permissionWarning: some View {
        if !windowLayoutStore.hasAccessibilityPermission {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
                    .font(.system(size: 15, weight: .semibold))

                VStack(alignment: .leading, spacing: 3) {
                    Text(L10n.string("windows.permission.title", "Bedienungshilfen erforderlich"))
                        .font(.caption.weight(.semibold))
                    Text(L10n.string(
                        "windows.permission.detail",
                        "Fenster holen, zurückschicken, speichern und snappen benötigen Bedienungshilfen-Zugriff für die aktuelle DisplayPilot-App unter /Applications."
                    ))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                }

                Spacer()

                Button {
                    windowLayoutStore.requestAccessibilityPermission()
                } label: {
                    Label(L10n.string("windows.permission.open", "Erlauben"), systemImage: "lock.open")
                }
                .buttonStyle(.glass)
            }
            .padding(10)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .stroke(.orange.opacity(0.28), lineWidth: 1)
            }
        }
    }

    func exportLayouts() {
        guard let url = panelService.exportURL() else {
            return
        }

        windowLayoutStore.exportLayouts(to: url)
    }

    func importLayouts() {
        guard let url = panelService.importURL() else {
            return
        }

        windowLayoutStore.importLayouts(from: url)
    }
}
