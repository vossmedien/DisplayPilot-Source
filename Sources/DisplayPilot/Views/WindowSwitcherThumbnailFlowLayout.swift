import SwiftUI

struct WindowSwitcherThumbnailFlowLayout: Layout {
    let spacing: CGFloat

    func sizeThatFits(
        proposal: ProposedViewSize,
        subviews: Subviews,
        cache: inout ()
    ) -> CGSize {
        let sizes = subviews.map { $0.sizeThatFits(.unspecified) }
        let availableWidth = proposal.width ?? naturalWidth(for: sizes)
        let frames = Self.itemFrames(
            itemSizes: sizes,
            availableWidth: availableWidth,
            spacing: spacing
        )
        let height = frames.map(\.maxY).max() ?? 0

        return CGSize(width: availableWidth, height: height)
    }

    func placeSubviews(
        in bounds: CGRect,
        proposal: ProposedViewSize,
        subviews: Subviews,
        cache: inout ()
    ) {
        let sizes = subviews.map { $0.sizeThatFits(.unspecified) }
        let frames = Self.itemFrames(
            itemSizes: sizes,
            availableWidth: bounds.width,
            spacing: spacing
        )

        for (index, frame) in frames.enumerated() {
            subviews[index].place(
                at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY),
                anchor: .topLeading,
                proposal: ProposedViewSize(frame.size)
            )
        }
    }

    private func naturalWidth(for sizes: [CGSize]) -> CGFloat {
        sizes.reduce(CGFloat.zero) { $0 + $1.width } + CGFloat(max(sizes.count - 1, 0)) * spacing
    }

    /// Resolves the exact row geometry used by the SwiftUI layout. Keeping the
    /// algorithm pure makes portrait/landscape transitions regression-testable,
    /// while the caller still measures the real rendered subviews on every pass.
    static func itemFrames(
        itemSizes: [CGSize],
        availableWidth: CGFloat,
        spacing: CGFloat
    ) -> [CGRect] {
        let maxWidth = max(1, availableWidth)
        var rows: [Row] = []
        var currentItems: [RowItem] = []
        var currentWidth: CGFloat = 0
        var currentHeight: CGFloat = 0

        for (offset, size) in itemSizes.enumerated() {
            let proposedWidth = currentItems.isEmpty ? size.width : currentWidth + spacing + size.width
            if !currentItems.isEmpty, proposedWidth > maxWidth {
                rows.append(Row(items: currentItems, width: currentWidth, height: currentHeight))
                currentItems = []
                currentWidth = 0
                currentHeight = 0
            }

            currentItems.append(RowItem(index: offset, size: size))
            currentWidth = currentItems.count == 1 ? size.width : currentWidth + spacing + size.width
            currentHeight = max(currentHeight, size.height)
        }

        if !currentItems.isEmpty {
            rows.append(Row(items: currentItems, width: currentWidth, height: currentHeight))
        }

        var frames = Array(repeating: CGRect.zero, count: itemSizes.count)
        var y: CGFloat = 0
        for row in rows {
            var x = max(0, (maxWidth - row.width) / 2)
            for item in row.items {
                frames[item.index] = CGRect(origin: CGPoint(x: x, y: y), size: item.size)
                x += item.size.width + spacing
            }
            y += row.height + spacing
        }
        return frames
    }

    private struct Row {
        let items: [RowItem]
        let width: CGFloat
        let height: CGFloat
    }

    private struct RowItem {
        let index: Int
        let size: CGSize
    }
}
