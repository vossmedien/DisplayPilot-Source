import SwiftUI

struct WindowTabGroupSettingsView: View {
    @ObservedObject var store: WindowTabGroupStore
    @Binding var settings: WindowManagementSettings
    @State private var deletionCandidate: WindowTabGroup?

    var body: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 11) {
                Toggle(isOn: $settings.isWindowTabGroupsEnabled) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(L10n.string("windows.tabGroups.enabled", "Fenster-Tabs aktivieren"))
                            .font(.subheadline.weight(.semibold))
                        Text(L10n.string(
                            "windows.tabGroups.enabled.help",
                            "Verwandte Fenster teilen sich Position, Größe, Monitor und Space; genau ein Fenster bleibt sichtbar."
                        ))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    }
                }
                .accessibilityIdentifier("window-tab-groups-enabled")

                if settings.isWindowTabGroupsEnabled {
                    Divider()
                    Toggle(
                        L10n.string("windows.tabGroups.showStrip", "Kompakte Tab-Leiste am Fenster anzeigen"),
                        isOn: $settings.showsWindowTabStrip
                    )
                    Toggle(
                        L10n.string(
                            "windows.tabGroups.captureFrame",
                            "Manuelle Positions- und Größenänderungen für die Gruppe übernehmen"
                        ),
                        isOn: $settings.capturesManualWindowTabGroupFrame
                    )
                    Toggle(
                        L10n.string(
                            "windows.tabGroups.dragMerge",
                            "Fenster durch Ziehen auf eine fremde Titelleiste stapeln"
                        ),
                        isOn: $settings.isWindowTabGroupDragMergeEnabled
                    )
                    .help(L10n.string(
                        "windows.tabGroups.dragMerge.help",
                        "Halte ein gezogenes Fenster kurz über der Titelleiste eines anderen Fensters und lasse es nach der Vorschau los."
                    ))
                    .accessibilityIdentifier("window-tab-groups-drag-merge-enabled")

                    if settings.isWindowTabGroupDragMergeEnabled {
                        windowTabGroupDragActivationControls
                    }

                    Label(
                        windowTabGroupCreationHelp,
                        systemImage: "cursorarrow.motionlines"
                    )
                    .font(.caption)
                    .foregroundStyle(.secondary)

                    if let pendingMember = store.pendingMember {
                        pendingRow(pendingMember)
                    }

                    if store.groups.isEmpty {
                        Label(
                            L10n.string("windows.tabGroups.empty", "Noch keine Fenstergruppen angelegt."),
                            systemImage: "rectangle.stack.badge.plus"
                        )
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    } else {
                        ForEach(store.groups) { group in
                            groupCard(group)
                        }
                    }

                    if let message = store.lastMessage {
                        Text(message).font(.caption).foregroundStyle(.secondary)
                    }
                    if let error = store.lastError {
                        StatusMessageView(message: error, style: .error)
                    }
                }
            }
            .padding(4)
        } label: {
            Label(L10n.string("windows.tabGroups.title", "Fenster-Tabs"), systemImage: "rectangle.stack")
        }
        .confirmationDialog(
            L10n.string("windows.tabGroups.delete.confirm", "Fenstergruppe löschen?"),
            isPresented: Binding(
                get: { deletionCandidate != nil },
                set: { if !$0 { deletionCandidate = nil } }
            ),
            presenting: deletionCandidate
        ) { group in
            Button(L10n.string("windows.tabGroups.delete", "Gruppe löschen"), role: .destructive) {
                store.delete(groupID: group.id)
                deletionCandidate = nil
            }
        } message: { _ in
            Text(L10n.string(
                "windows.tabGroups.delete.help",
                "Nur die Gruppierung wird entfernt. Kein Fenster wird geschlossen; alle verfügbaren Fenster werden wieder einzeln sichtbar."
            ))
        }
    }

    private func pendingRow(_ member: WindowTabGroupMember) -> some View {
        HStack(spacing: 8) {
            ProgressView().controlSize(.small)
            Text(L10n.format(
                "windows.tabGroups.pending.settings",
                "%@ wartet auf ein zweites Fenster.",
                member.displayName
            ))
            .font(.caption)
            Spacer()
            Button(L10n.string("windows.tabGroups.cancel", "Abbrechen")) {
                store.cancelPendingGroup()
            }
            .controlSize(.small)
        }
        .padding(8)
        .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 8))
    }

    private func groupCard(_ group: WindowTabGroup) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                TextField(
                    L10n.string("windows.tabGroups.name", "Gruppenname"),
                    text: Binding(
                        get: { store.group(withID: group.id)?.name ?? group.name },
                        set: { store.rename(groupID: group.id, name: $0) }
                    )
                )
                .textFieldStyle(.roundedBorder)
                Button { store.selectRelative(groupID: group.id, offset: -1) } label: {
                    Image(systemName: "chevron.left")
                }
                .help(L10n.string("windows.tabGroups.previous", "Vorheriger Tab"))
                .disabled(!store.allowsRuntimeMutation)
                Button { store.selectRelative(groupID: group.id, offset: 1) } label: {
                    Image(systemName: "chevron.right")
                }
                .help(L10n.string("windows.tabGroups.next", "Nächster Tab"))
                .disabled(!store.allowsRuntimeMutation)
                Button(role: .destructive) { deletionCandidate = group } label: {
                    Image(systemName: "trash")
                }
                .help(L10n.string("windows.tabGroups.delete", "Gruppe löschen"))
                .disabled(!store.allowsRuntimeMutation)
            }
            ForEach(group.members) { member in
                let available = store.isAvailable(member)
                HStack(spacing: 8) {
                    AppIconView(bundleIdentifier: member.bundleIdentifier, size: 18)
                    Text(member.displayName).lineLimit(1)
                    Spacer()
                    Image(systemName: available ? "checkmark.circle.fill" : "pause.circle")
                        .foregroundStyle(available ? Color.green : Color.secondary)
                        .help(available
                            ? L10n.string("windows.tabGroups.available", "Fenster verfügbar")
                            : L10n.string("windows.tabGroups.unavailable", "Fenster derzeit nicht verfügbar"))
                }
                .font(.caption)
            }
        }
        .padding(10)
        .background(.quaternary.opacity(0.35), in: RoundedRectangle(cornerRadius: 10))
        .accessibilityIdentifier("window-tab-group-\(group.id)")
    }
}
