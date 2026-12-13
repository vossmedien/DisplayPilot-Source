import SwiftUI

struct MenuBarItemSettingsCard: View {
    @ObservedObject var store: MenuBarControlStore
    let hasAccessibilityPermission: Bool
    @Binding var selectedItemID: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                SectionHeader(
                    title: L10n.string("menuBar.items.title", "Statussymbole"),
                    systemImage: "circle.grid.3x3"
                )
                Spacer()
                Text(L10n.plural(
                    "menuBar.items.count",
                    count: store.items.count,
                    zero: "Keine erkannt",
                    one: "Eines erkannt",
                    other: "%d erkannt"
                ))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            content
        }
        .onAppear { ensureSelection() }
        .onChange(of: store.items.map(\.id)) { _, _ in ensureSelection() }
    }

    @ViewBuilder
    private var content: some View {
        if !hasAccessibilityPermission {
            unavailable(
                title: L10n.string("menuBar.items.permission.title", "Bedienungshilfen erforderlich"),
                detail: L10n.string(
                    "menuBar.items.permission.detail",
                    "Nach der Freigabe erscheinen hier die erreichbaren Statussymbole."
                ),
                systemImage: "hand.raised"
            )
        } else if store.items.isEmpty {
            unavailable(
                title: L10n.string("menuBar.items.empty.title", "Keine Statussymbole erkannt"),
                detail: L10n.string(
                    "menuBar.items.empty.detail",
                    "Aktualisiere die Liste. Einige Systemelemente werden von macOS erst nach einer Interaktion über Accessibility bereitgestellt."
                ),
                systemImage: "menubar.rectangle"
            )
        } else {
            HStack(alignment: .top, spacing: 0) {
                ScrollView {
                    LazyVStack(spacing: 3) {
                        ForEach(store.items) { item in
                            MenuBarItemSourceRow(
                                store: store,
                                item: item,
                                isSelected: selectedItemID == item.id
                            ) {
                                selectedItemID = item.id
                            }
                        }
                    }
                    .padding(6)
                }
                .frame(width: 238)
                .frame(minHeight: 260, maxHeight: 430)
                .background(.thinMaterial)

                Divider()

                if let selectedItem {
                    MenuBarItemInspector(store: store, item: selectedItem)
                        .frame(maxWidth: .infinity, minHeight: 260, alignment: .topLeading)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .stroke(.primary.opacity(0.1), lineWidth: 1)
            }
        }
    }

    private var selectedItem: MenuBarItemDescriptor? {
        store.items.first { $0.id == selectedItemID }
    }

    private func unavailable(title: String, detail: String, systemImage: String) -> some View {
        ContentUnavailableView(
            title,
            systemImage: systemImage,
            description: Text(detail)
        )
        .frame(maxWidth: .infinity, minHeight: 180)
    }

    private func ensureSelection() {
        guard selectedItem == nil else { return }
        selectedItemID = store.items.first?.id
    }
}

private struct MenuBarItemSourceRow: View {
    @ObservedObject var store: MenuBarControlStore
    let item: MenuBarItemDescriptor
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(nsImage: store.icon(for: item))
                    .resizable()
                    .scaledToFit()
                    .frame(width: 20, height: 20)

                VStack(alignment: .leading, spacing: 1) {
                    Text(item.title)
                        .font(.subheadline.weight(.medium))
                        .lineLimit(1)
                    Text(item.ownerName)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                Spacer(minLength: 4)

                Image(systemName: store.rule(for: item.id).placement.systemImage)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 7)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .background(isSelected ? Color.accentColor.opacity(0.16) : .clear)
        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
        .draggable(item.id)
        .dropDestination(for: String.self) { itemIDs, _ in
            guard let movingItemID = itemIDs.first else { return false }
            store.moveItem(movingItemID, before: item.id)
            return true
        }
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
