import SwiftUI

extension WindowLayoutSettingsSection {
    @ViewBuilder
    var snapshotDetail: some View {
        if let snapshot = windowLayoutStore.selectedSnapshot {
            VStack(alignment: .leading, spacing: 12) {
                selectedSnapshotHeader
                WindowLayoutShortcutAutomationButton(snapshot: snapshot, automationStore: automationStore)
                snapshotMetadata(snapshot)
                layoutScope(for: snapshot)
                restorationPolicyEditor(for: snapshot)
                autoRestoreEditor(for: snapshot)
                windowList(for: snapshot)
            }
        } else {
            emptySnapshotDetail
        }
    }

    private var selectedSnapshotHeader: some View {
        HStack(spacing: 10) {
            TextField(
                L10n.string("windows.layout.name", "Layoutname"),
                text: Binding(
                    get: { windowLayoutStore.selectedSnapshot?.name ?? "" },
                    set: { windowLayoutStore.renameSelectedLayout($0) }
                )
            )
            .textFieldStyle(.roundedBorder)

            if windowLayoutStore.canPerformWindowLayoutActions {
                Button {
                    windowLayoutStore.updateSelectedLayout(displaySnapshot: displayStore.snapshot)
                } label: {
                    Label(L10n.string("windows.layout.update", "Aktuelles Setup übernehmen"), systemImage: "arrow.triangle.2.circlepath")
                }
                .buttonStyle(.glass)
                .disabled(windowLayoutStore.isWorking)

                Button {
                    windowLayoutStore.restoreSelectedLayout(displaySnapshot: displayStore.snapshot)
                } label: {
                    Label(L10n.string("windows.layout.restore", "Wiederherstellen"), systemImage: "arrow.down.left.and.arrow.up.right")
                }
                .buttonStyle(.glass)
                .disabled(windowLayoutStore.isWorking)
            }
        }
    }

    private var emptySnapshotDetail: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(L10n.string("windows.layout.empty", "Noch kein Fensterlayout gespeichert."))
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(L10n.string(
                "windows.layout.empty.detail",
                "Ein Fensterlayout speichert App-Fenster über Displays und Spaces hinweg und kann sie später gemeinsam zurücksetzen."
            ))
            .font(.caption2)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
            if windowLayoutStore.canPerformWindowLayoutActions {
                Button {
                    windowLayoutStore.captureNewLayout(displaySnapshot: displayStore.snapshot)
                } label: {
                    Label(L10n.string("windows.layout.save", "Fensterlayout speichern"), systemImage: "plus")
                }
                .buttonStyle(.glass)
            }

        }
    }

    private func snapshotMetadata(_ snapshot: WindowLayoutSnapshot) -> some View {
        HStack(spacing: 14) {
            Label(
                L10n.plural(
                    "windows.layout.windowCount",
                    count: snapshot.windows.count,
                    zero: "Keine Fenster",
                    one: "Ein Fenster",
                    other: "%d Fenster"
                ),
                systemImage: "macwindow"
            )
            Label(
                snapshot.capturedAt.formatted(date: .abbreviated, time: .shortened),
                systemImage: "clock"
            )
            if snapshot.includesWindowTabGroups {
                Label(
                    L10n.plural(
                        "windows.layout.stackCount",
                        count: snapshot.windowTabGroups.count,
                        zero: "Keine Stapel",
                        one: "Ein Stapel",
                        other: "%d Stapel"
                    ),
                    systemImage: "square.stack.3d.up"
                )
            }
        }
        .font(.caption)
        .foregroundStyle(.secondary)
    }

    private func layoutScope(for snapshot: WindowLayoutSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 10) {
                Label(
                    L10n.plural(
                        "windows.layout.appCount",
                        count: snapshot.layoutAppCount,
                        zero: "Keine Apps",
                        one: "Eine App",
                        other: "%d Apps"
                    ),
                    systemImage: "app"
                )

                Label(
                    L10n.plural(
                        "windows.layout.displayCount",
                        count: snapshot.layoutDisplayCount,
                        zero: "Keine Displays",
                        one: "Ein Display",
                        other: "%d Displays"
                    ),
                    systemImage: "display.2"
                )

                if snapshot.layoutSpaceCount > 0 {
                    Label(
                        L10n.plural(
                            "windows.layout.spaceCount",
                            count: snapshot.layoutSpaceCount,
                            zero: "Keine Spaces",
                            one: "Ein Space",
                            other: "%d Spaces"
                        ),
                        systemImage: "square.stack.3d.up"
                    )
                    .fixedSize()
                }

                Label(
                    snapshot.dominantLayoutRestorationPolicyTitle,
                    systemImage: "arrow.down.left.and.arrow.up.right"
                )
            }
            .font(.caption)
            .foregroundStyle(.secondary)

            Text(L10n.string(
                "windows.layout.scope.detail",
                "Position, Display und Space werden pro Fenster gespeichert. Fensterstapel enthalten zusätzlich ihren gemeinsamen Rahmen und den aktiven Tab. Fehlende Ziele werden mit einem sicheren Fallback behandelt."
            ))
            .font(.caption2)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
        }
        .padding(9)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
    }

    private func restorationPolicyEditor(for snapshot: WindowLayoutSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(L10n.string("windows.layout.restorePolicy.title", "Wiederherstellung"))
                    .font(.caption.weight(.semibold))

                Spacer()

                Picker(
                    L10n.string("windows.layout.restorePolicy.title", "Wiederherstellung"),
                    selection: Binding(
                        get: { snapshot.dominantLayoutRestorationPolicy },
                        set: { windowLayoutStore.setRestorationPolicyForSelectedLayout($0) }
                    )
                ) {
                    ForEach(WindowRestorationPolicy.allCases, id: \.self) { policy in
                        Text(policy.title).tag(policy)
                    }
                }
                .labelsHidden()
                .pickerStyle(.menu)
                .disabled(snapshot.windows.isEmpty)
            }

            Text(snapshot.dominantLayoutRestorationPolicy.detail)
                .font(.caption2)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func autoRestoreEditor(for snapshot: WindowLayoutSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Toggle(
                L10n.string("windows.layout.autoRestore.toggle", "Automatisch wiederherstellen"),
                isOn: Binding(
                    get: { snapshot.autoRestoreEnabled },
                    set: { windowLayoutStore.setAutoRestoreEnabled($0, forSnapshotID: snapshot.id) }
                )
            )
            .toggleStyle(.switch)
            .controlSize(.small)

            Text(L10n.string(
                "windows.layout.autoRestore.toggle.detail",
                "Stellt dieses Layout wieder her, sobald diese Monitor-Konstellation verbunden ist – beim Anstecken, nach dem Aufwachen und nach dem Entsperren."
            ))
            .font(.caption2)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)

            Text(L10n.string(
                "windows.layout.autoRestore.limits",
                "Minimierte und Vollbild-Fenster bleiben unverändert; Apps, die noch starten, werden kurz nachgezogen. Spaces werden nur verschoben, wenn macOS die vorhandene Space-Anbindung zulässt."
            ))
            .font(.caption2)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
        }
    }
}
