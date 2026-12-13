import SwiftUI

struct ClipboardLibrarySidebar: View {
    @ObservedObject var store: ClipboardLibraryStore
    @Binding var editingCollection: ClipboardCollection?
    @Binding var editingSmartCollection: SmartCollectionRule?
    @Binding var deleteRequest: ClipboardLibraryDeleteRequest?
    private let categories: [ClipboardClassification] = [
        .text, .link, .image, .file, .color, .code, .json, .email, .phoneNumber
    ]

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 2) {
                ClipboardLibrarySidebarRow(
                    title: L10n.string("clipboard.library.history", "Verlauf"),
                    systemImage: "clock.arrow.circlepath",
                    isSelected: store.selection == .history
                ) { store.select(.history) }
                ClipboardLibrarySidebarRow(
                    title: L10n.string("clipboard.library.pinned", "Angeheftet"),
                    systemImage: "pin.fill",
                    isSelected: store.selection == .pinned
                ) { store.select(.pinned) }

                sectionTitle(L10n.string("clipboard.library.categories", "Kategorien"))
                ForEach(categories, id: \.self) { category in
                    ClipboardLibrarySidebarRow(
                        title: category.localizedTitle,
                        systemImage: category.systemImage,
                        isSelected: store.selection == .classification(category)
                    ) { store.select(.classification(category)) }
                }

                ClipboardLibraryContextSections(store: store)

                sectionHeader(
                    L10n.string("clipboard.library.collections", "Sammlungen"),
                    help: L10n.string("clipboard.library.newCollection", "Neue Sammlung")
                ) {
                    editingCollection = ClipboardCollection(name: "")
                }
                ForEach(store.collections) { collection in
                    ClipboardCollectionDropRow(
                        collection: collection,
                        store: store,
                        edit: { editingCollection = collection },
                        delete: { deleteRequest = .collection(collection) }
                    )
                }
                if !store.collections.isEmpty {
                    ClipboardCollectionEndDropTarget(
                        isHorizontal: false
                    ) { payload in
                        Task { await store.reorderCollection(payload, before: nil) }
                    }
                }

                sectionHeader(
                    L10n.string("clipboard.library.smartCollections", "Intelligente Sammlungen"),
                    help: L10n.string("clipboard.library.newSmartCollection", "Neue intelligente Sammlung")
                ) {
                    editingSmartCollection = SmartCollectionRule(name: "")
                }
                ForEach(store.smartCollections) { collection in
                    ClipboardLibrarySidebarRow(
                        title: collection.name,
                        systemImage: "folder.badge.gearshape",
                        isSelected: store.selection == .smartCollection(collection.id)
                    ) { store.select(.smartCollection(collection.id)) }
                    .contextMenu {
                        Button(L10n.string("common.edit", "Bearbeiten")) { editingSmartCollection = collection }
                        Button(L10n.string("common.delete", "Löschen"), role: .destructive) {
                            deleteRequest = .smartCollection(collection)
                        }
                    }
                }

                sectionTitle(L10n.string("clipboard.library.productivity", "Produktivität"))
                if let stack = store.activeStack {
                    ClipboardLibrarySidebarRow(
                        title: L10n.string("clipboard.library.stack", "Stack"),
                        systemImage: "square.stack.3d.up",
                        badge: "\(stack.remainingCount)",
                        isSelected: store.selection == .stack
                    ) { store.select(.stack) }
                    .contextMenu {
                        Button(L10n.string("clipboard.stack.copyNext", "Nächsten Eintrag kopieren")) {
                            Task { await store.copyNextStackItem() }
                        }
                        Button(L10n.string("clipboard.stack.clear", "Stack leeren"), role: .destructive) {
                            Task { await store.clearStack() }
                        }
                    }
                }
                ClipboardLibrarySidebarRow(
                    title: L10n.string("clipboard.library.snippets", "Snippets"),
                    systemImage: "text.quote",
                    isSelected: store.selection == .snippets
                ) { store.select(.snippets) }
            }
            .padding(8)
        }
        .frame(width: 205)
    }

    private func sectionTitle(_ title: String) -> some View {
        Text(title.uppercased())
            .font(.caption2.weight(.semibold))
            .foregroundStyle(.secondary)
            .padding(.horizontal, 8)
            .padding(.top, 12)
            .padding(.bottom, 3)
    }

    private func sectionHeader(_ title: String, help: String, action: @escaping () -> Void) -> some View {
        HStack(spacing: 6) {
            Text(title.uppercased())
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.82)
            Spacer(minLength: 4)
            Button(action: action) { Image(systemName: "plus") }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
                .help(help)
        }
        .padding(.leading, 8)
        .padding(.trailing, 7)
        .padding(.top, 12)
        .padding(.bottom, 3)
    }

}

struct ClipboardLibrarySidebarRow: View {
    let title: String
    let systemImage: String
    var tint: Color = .secondary
    var badge: String? = nil
    let isSelected: Bool
    let action: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: systemImage)
                    .foregroundStyle(isSelected ? Color.accentColor : tint)
                    .frame(width: 16)
                Text(title)
                    .lineLimit(1)
                    .truncationMode(.tail)
                Spacer(minLength: 0)
                if let badge {
                    Text(badge)
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
            }
            .font(.callout)
            .padding(.horizontal, 8)
            .frame(height: 29)
            .contentShape(Rectangle())
            .background(background, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
    }

    private var background: Color {
        if isSelected { return Color.accentColor.opacity(0.16) }
        if isHovered { return Color.primary.opacity(0.07) }
        return .clear
    }
}
