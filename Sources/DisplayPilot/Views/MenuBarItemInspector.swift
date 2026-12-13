import SwiftUI

struct MenuBarItemInspector: View {
    @ObservedObject var store: MenuBarControlStore
    let item: MenuBarItemDescriptor

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 10) {
                Image(nsImage: store.icon(for: item))
                    .resizable()
                    .scaledToFit()
                    .frame(width: 30, height: 30)
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.title).font(.headline).lineLimit(1)
                    Text(item.ownerName).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
            }

            LabeledContent(L10n.string("menuBar.item.placement", "Darstellung")) {
                Picker("", selection: placementBinding) {
                    ForEach(availablePlacements, id: \.self) { placement in
                        Label(placement.title, systemImage: placement.systemImage).tag(placement)
                    }
                }
                .labelsHidden()
                .frame(minWidth: 210)
            }

            if rule.placement == .group {
                LabeledContent(L10n.string("menuBar.item.group", "Gruppe")) {
                    Picker("", selection: groupBinding) {
                        ForEach(store.configuration.groups) { group in
                            Label(group.name, systemImage: group.systemImage).tag(group.id)
                        }
                    }
                    .labelsHidden()
                    .frame(minWidth: 210)
                }
            }

            if rule.placement == .shelf || rule.placement == .group {
                displayVisibility
            }

            Spacer(minLength: 0)

            HStack(spacing: 8) {
                Button {
                    store.activate(itemID: item.id)
                } label: {
                    Label(L10n.string("menuBar.item.test", "Statussymbol öffnen"), systemImage: "cursorarrow.click")
                }
                .buttonStyle(.glass)
                .help(L10n.string("menuBar.item.test.help", "Öffnet das Statussymbol testweise."))

                if rule.placement != .system {
                    Button {
                        store.requestMoveIntoManagedSection(itemID: item.id)
                    } label: {
                        Image(systemName: "arrow.left.to.line")
                    }
                    .buttonStyle(.glass)
                    .help(L10n.string("menuBar.item.move", "In den verwalteten Bereich verschieben"))
                }
            }
            .controlSize(.small)
        }
        .padding(14)
    }

    private var displayVisibility: some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(L10n.string("menuBar.item.displays", "Auf Displays anzeigen"))
                .font(.caption.weight(.semibold))

            if store.displays.isEmpty {
                Text(L10n.string("menuBar.item.displays.none", "Kein angeschlossenes Display verfügbar."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(store.displays) { display in
                    Toggle(
                        display.name,
                        isOn: Binding(
                            get: { rule.isVisible(on: display.id) },
                            set: { store.setItem(item.id, visibleOn: display.id, isVisible: $0) }
                        )
                    )
                    .toggleStyle(.checkbox)
                    .lineLimit(1)
                }
            }
        }
    }

    private var rule: MenuBarItemRule { store.rule(for: item.id) }

    private var availablePlacements: [MenuBarItemPlacement] {
        store.configuration.groups.isEmpty
            ? MenuBarItemPlacement.allCases.filter { $0 != .group }
            : MenuBarItemPlacement.allCases
    }

    private var placementBinding: Binding<MenuBarItemPlacement> {
        Binding(
            get: { rule.placement },
            set: { placement in
                let groupID = placement == .group ? store.configuration.groups.first?.id : nil
                store.setPlacement(placement, for: item.id, groupID: groupID)
            }
        )
    }

    private var groupBinding: Binding<String> {
        Binding(
            get: { rule.groupID ?? store.configuration.groups.first?.id ?? "" },
            set: { store.setGroup($0, for: item.id) }
        )
    }
}
