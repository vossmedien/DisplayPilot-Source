import AppKit
import SwiftUI

struct ClipboardSnippetRow: View {
    let snippet: ClipboardSnippet
    let collections: [ClipboardCollection]
    let copy: () -> Void
    let edit: () -> Void
    let delete: () -> Void
    @State private var isHovered = false

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "text.quote")
                .font(.title3)
                .foregroundStyle(.secondary)
                .frame(width: 26, height: 26)
            VStack(alignment: .leading, spacing: 5) {
                title
                Text(snippet.template)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .lineLimit(3)
                    .textSelection(.enabled)
                assignedCollections
            }
            Spacer(minLength: 8)
            actions
        }
        .padding(10)
        .background(background, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .stroke(Color(nsColor: .separatorColor).opacity(0.55), lineWidth: 1)
        }
        .contentShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
        .onDrag {
            ClipboardDragPayload.entries(
                ClipboardLibraryDragPayload(snippetIDs: [snippet.id])
            ).makeItemProvider()
        } preview: {
            Label(
                L10n.string("clipboard.shelf.drag.help", "In einen Ordner ziehen"),
                systemImage: "folder.badge.plus"
            )
            .padding(8)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 7))
            .onDisappear { ClipboardDragPayload.finishSession() }
        }
        .onHover { isHovered = $0 }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(snippet.name)
    }

    private var title: some View {
        HStack(spacing: 7) {
            Text(snippet.name)
                .font(.callout.weight(.semibold))
                .lineLimit(1)
            if let keyword = snippet.keyword {
                Text(keyword)
                    .font(.caption.monospaced())
                    .lineLimit(1)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(.quaternary, in: Capsule())
            }
        }
    }

    @ViewBuilder
    private var assignedCollections: some View {
        let assigned = collections.filter { snippet.collectionIDs.contains($0.id) }
        if !assigned.isEmpty {
            HStack(spacing: 5) {
                ForEach(assigned.prefix(3)) { collection in
                    Circle().fill(collection.displayColor).frame(width: 7, height: 7)
                    Text(collection.name).lineLimit(1)
                }
            }
            .font(.caption2)
            .foregroundStyle(.tertiary)
        }
    }

    private var actions: some View {
        HStack(spacing: 8) {
            Image(systemName: "arrow.up.and.down.and.arrow.left.and.right")
                .frame(width: 22, height: 22)
                .contentShape(Rectangle())
                .help(L10n.string("clipboard.shelf.drag.help", "In einen Ordner ziehen"))
                .accessibilityLabel(L10n.string("clipboard.shelf.drag.help", "In einen Ordner ziehen"))
                .accessibilityIdentifier("clipboard.library.snippet.drag.\(snippet.id)")
            Button(action: copy) { Image(systemName: "doc.on.doc") }
                .help(L10n.string("clipboard.library.item.copy", "Kopieren"))
            Button(action: edit) { Image(systemName: "pencil") }
                .help(L10n.string("common.edit", "Bearbeiten"))
            Button(action: delete) { Image(systemName: "trash") }
                .foregroundStyle(.red)
                .help(L10n.string("common.delete", "Löschen"))
        }
        .buttonStyle(.borderless)
    }

    private var background: Color {
        isHovered ? Color.primary.opacity(0.055) : Color(nsColor: .controlBackgroundColor).opacity(0.72)
    }
}
