import SwiftUI

struct MenuBarGroupSettingsCard: View {
    @ObservedObject var store: MenuBarControlStore
    @State private var newGroupName = ""

    private let groupIcons = ["folder", "briefcase", "network", "cloud", "music.note", "gamecontroller", "wrench.and.screwdriver"]

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionHeader(
                title: L10n.string("menuBar.groups.title", "Gruppen"),
                systemImage: "folder"
            )

            Text(L10n.string(
                "menuBar.groups.detail",
                "Eine Gruppe belegt nur ein Symbol in der Display-Ablage. Beim Anklicken öffnet sich ein kompaktes Raster mit den zugeordneten Statussymbolen."
            ))
            .font(.caption)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)

            ForEach(store.configuration.groups) { group in
                HStack(spacing: 8) {
                    Menu {
                        ForEach(groupIcons, id: \.self) { systemImage in
                            Button {
                                store.setGroupIcon(id: group.id, systemImage: systemImage)
                            } label: {
                                Label(systemImage, systemImage: systemImage)
                            }
                        }
                    } label: {
                        Image(systemName: group.systemImage)
                            .frame(width: 24, height: 24)
                    }
                    .menuStyle(.button)

                    TextField(
                        L10n.string("menuBar.group.name", "Gruppenname"),
                        text: Binding(
                            get: { group.name },
                            set: { store.renameGroup(id: group.id, name: $0) }
                        )
                    )

                    Text(memberCount(for: group))
                        .font(.caption)
                        .foregroundStyle(.secondary)

                    Button(role: .destructive) {
                        store.removeGroup(id: group.id)
                    } label: {
                        Image(systemName: "trash")
                    }
                    .buttonStyle(.glass)
                    .help(L10n.string("menuBar.group.delete", "Gruppe löschen"))
                }
                .controlSize(.small)
            }

            HStack(spacing: 8) {
                TextField(
                    L10n.string("menuBar.group.new.placeholder", "Neue Gruppe"),
                    text: $newGroupName
                )
                .onSubmit(addGroup)

                Button(action: addGroup) {
                    Label(L10n.string("menuBar.group.add", "Gruppe hinzufügen"), systemImage: "plus")
                }
                .buttonStyle(.glass)
                .disabled(newGroupName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(12)
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private func memberCount(for group: MenuBarItemGroup) -> String {
        let count = store.configuration.itemRules.filter { $0.groupID == group.id && $0.placement == .group }.count
        return L10n.plural(
            "menuBar.group.memberCount",
            count: count,
            zero: "Keine Symbole",
            one: "Ein Symbol",
            other: "%d Symbole"
        )
    }

    private func addGroup() {
        let name = newGroupName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }
        store.addGroup(named: name)
        newGroupName = ""
    }
}
