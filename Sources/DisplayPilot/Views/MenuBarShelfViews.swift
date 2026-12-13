import AppKit
import SwiftUI

struct MenuBarShelfView: View {
    let entries: [MenuBarShelfEntry]
    let icon: (MenuBarItemDescriptor) -> NSImage
    let onSelect: (MenuBarShelfEntry) -> Void

    var body: some View {
        HStack(spacing: 2) {
            ForEach(entries) { entry in
                MenuBarShelfButton(entry: entry, icon: icon) { onSelect(entry) }
            }
        }
        .padding(.horizontal, MenuBarShelfLayoutResolver.horizontalPadding)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .stroke(.primary.opacity(0.1), lineWidth: 0.5)
        }
    }
}

private struct MenuBarShelfButton: View {
    let entry: MenuBarShelfEntry
    let icon: (MenuBarItemDescriptor) -> NSImage
    let action: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            Group {
                switch entry {
                case .item(let item):
                    Image(nsImage: icon(item)).resizable().scaledToFit()
                case .group(let group, _):
                    Image(systemName: group.systemImage).font(.system(size: 13, weight: .semibold))
                }
            }
            .frame(width: 17, height: 17)
            .frame(width: 25, height: 23)
            .background(isHovered ? Color.primary.opacity(0.1) : .clear, in: RoundedRectangle(cornerRadius: 5))
        }
        .buttonStyle(.plain)
        .help(helpText)
        .onHover { isHovered = $0 }
    }

    private var helpText: String {
        switch entry {
        case .item(let item): return item.title
        case .group(let group, let items):
            let symbolCount = L10n.plural(
                "menuBar.symbolCount",
                count: items.count,
                zero: "keine Symbole",
                one: "ein Symbol",
                other: "%d Symbole"
            )
            return "\(group.name), \(symbolCount)"
        }
    }
}

struct MenuBarGroupPanelView: View {
    let group: MenuBarItemGroup
    let items: [MenuBarItemDescriptor]
    let icon: (MenuBarItemDescriptor) -> NSImage
    let onSelect: (MenuBarItemDescriptor) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label(group.name, systemImage: group.systemImage)
                .font(.subheadline.weight(.semibold))
                .lineLimit(1)
            LazyVGrid(columns: columns, spacing: 8) {
                ForEach(items) { item in
                    Button { onSelect(item) } label: {
                        VStack(spacing: 5) {
                            Image(nsImage: icon(item))
                                .resizable().scaledToFit().frame(width: 25, height: 25)
                            Text(item.title)
                                .font(.caption2).lineLimit(1).truncationMode(.middle)
                        }
                        .frame(width: 84, height: 62)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.glass)
                    .help(L10n.format("menuBar.item.open", "%@ öffnen", item.title))
                }
            }
        }
        .padding(12)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .stroke(.primary.opacity(0.14), lineWidth: 0.5)
        }
    }

    private var columns: [GridItem] {
        Array(repeating: GridItem(.fixed(84), spacing: 8), count: min(items.count, 5))
    }
}
