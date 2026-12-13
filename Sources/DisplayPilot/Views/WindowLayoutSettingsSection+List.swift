import SwiftUI

extension WindowLayoutSettingsSection {
    var snapshotList: some View {
        VStack(alignment: .leading, spacing: 8) {
            if windowLayoutStore.snapshots.isEmpty {
                Text(L10n.string("windows.layout.empty", "Noch kein Fensterlayout gespeichert."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                ForEach(windowLayoutStore.snapshots) { snapshot in
                    WindowLayoutSnapshotButton(
                        snapshot: snapshot,
                        isSelected: windowLayoutStore.selectedSnapshot?.id == snapshot.id
                    ) {
                        windowLayoutStore.selectSnapshot(snapshot.id)
                    }
                }
            }

            Divider()

            HStack(spacing: 6) {
                if windowLayoutStore.canPerformWindowLayoutActions {
                    Button {
                        windowLayoutStore.captureNewLayout(displaySnapshot: displayStore.snapshot)
                    } label: {
                        Image(systemName: "plus")
                    }
                    .buttonStyle(.glass)
                    .disabled(windowLayoutStore.isWorking)
                    .help(L10n.string("windows.layout.save", "Layout speichern"))
                }

                Button {
                    windowLayoutStore.duplicateSelectedLayout()
                } label: {
                    Image(systemName: "plus.square.on.square")
                }
                .buttonStyle(.glass)
                .disabled(windowLayoutStore.selectedSnapshot == nil || windowLayoutStore.isWorking)
                .help(L10n.string("windows.layout.duplicate", "Layout duplizieren"))

                Button {
                    windowLayoutStore.removeSelectedLayout()
                } label: {
                    Image(systemName: "trash")
                }
                .buttonStyle(.glass)
                .disabled(windowLayoutStore.selectedSnapshot?.isProtected != false || windowLayoutStore.isWorking)
                .help(L10n.string("windows.layout.remove", "Layout entfernen"))
            }
        }
    }
}
