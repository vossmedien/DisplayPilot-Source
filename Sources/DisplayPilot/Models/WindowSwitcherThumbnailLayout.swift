import CoreGraphics
import Foundation

struct WindowSwitcherThumbnailLayout: Equatable, Sendable {
    static let maximumColumnCount = 6
    static let cardHorizontalPadding: CGFloat = 42
    private static let referenceAspectRatio: CGFloat = 1.6

    let overlayWidth: CGFloat
    let columnCount: Int
    let minColumnWidth: CGFloat
    let maxColumnWidth: CGFloat
    let gridSpacing: CGFloat
    let previewHeight: CGFloat
    let fallbackIconSize: CGFloat
    let itemPadding: CGFloat
    let titleFontSize: CGFloat
    let subtitleFontSize: CGFloat
    let titleBlockHeight: CGFloat
    let itemCornerRadius: CGFloat
    let previewCornerRadius: CGFloat

    var maxPreviewPixelSize: CGSize {
        CGSize(width: maxPreviewContentWidth * 2, height: maxPreviewHeight * 2)
    }

    var itemHeight: CGFloat {
        maxPreviewHeight + itemChromeHeight
    }

    var maxPreviewContentWidth: CGFloat {
        max(64, maxColumnWidth - itemPadding * 2)
    }

    var maxPreviewHeight: CGFloat {
        previewHeight * 1.35
    }

    private var itemChromeHeight: CGFloat {
        8 + titleBlockHeight + itemPadding * 2
    }

    var appIconBadgeSize: CGFloat {
        max(26, min(34, fallbackIconSize * 0.64))
    }

    var appIconBadgeInset: CGFloat {
        max(7, itemPadding)
    }

    func itemWidth(for item: WindowSwitcherPresentationItem) -> CGFloat {
        itemWidth(forFrame: item.layoutFrame)
    }

    func previewSize(for item: WindowSwitcherPresentationItem) -> CGSize {
        previewSize(forFrame: item.layoutFrame)
    }

    func itemSize(for item: WindowSwitcherPresentationItem) -> CGSize {
        itemSize(forFrame: item.layoutFrame)
    }

    func itemWidth(forFrame frame: CGRect?) -> CGFloat {
        max(minColumnWidth, previewSize(forFrame: frame).width + itemPadding * 2)
    }

    func itemHeight(for item: WindowSwitcherPresentationItem) -> CGFloat {
        itemSize(for: item).height
    }

    func previewSize(forFrame frame: CGRect?) -> CGSize {
        let aspectRatio = normalizedAspectRatio(for: frame)
        let referenceArea = previewHeight * previewHeight * Self.referenceAspectRatio
        var width = sqrt(referenceArea * aspectRatio)
        var height = width / aspectRatio

        if width > maxPreviewContentWidth {
            width = maxPreviewContentWidth
            height = width / aspectRatio
        }
        if height > maxPreviewHeight {
            height = maxPreviewHeight
            width = height * aspectRatio
        }

        let minimumPreviewWidth = max(120, minColumnWidth - itemPadding * 2)
        if width < minimumPreviewWidth {
            let expandedHeight = minimumPreviewWidth / aspectRatio
            if expandedHeight <= maxPreviewHeight {
                width = minimumPreviewWidth
                height = expandedHeight
            }
        }

        return CGSize(width: width, height: height)
    }

    func contentHeight(for itemCount: Int) -> CGFloat {
        contentHeight(
            forItemFrames: Array<CGRect?>(
                repeating: nil,
                count: max(itemCount, 1)
            )
        )
    }

    func contentHeight(forItemFrames itemFrames: [CGRect?]) -> CGFloat {
        let frames = itemFrames.isEmpty ? [nil] : itemFrames
        let rows = frames
            .map(itemSize(forFrame:))
            .chunked(maxSize: max(columnCount, 1))
        let rowHeights = rows.map { row in row.map(\.height).max() ?? itemHeight }
        return rowHeights.reduce(CGFloat.zero, +) +
            CGFloat(max(rows.count - 1, 0)) * gridSpacing
    }

    func overlayWidth(forItemFrames itemFrames: [CGRect?]) -> CGFloat {
        let itemWidths = itemFrames.map(itemWidth(forFrame:))
        guard !itemWidths.isEmpty else {
            return overlayWidth
        }

        let rows = itemWidths.chunked(maxSize: max(columnCount, 1))
        let widestRow = rows.map(rowContentWidth(for:)).max() ?? maxColumnWidth
        return widestRow + Self.cardHorizontalPadding
    }

    func fitted(
        toOverlayWidth availableOverlayWidth: CGFloat,
        itemFrames: [CGRect?]
    ) -> WindowSwitcherThumbnailLayout {
        let normalizedFrames = itemFrames.isEmpty
            ? Array<CGRect?>(
                repeating: nil,
                count: columnCount
            )
            : itemFrames
        var fittedLayout = self

        while fittedLayout.columnCount > 1,
              fittedLayout.overlayWidth(forItemFrames: normalizedFrames) > availableOverlayWidth {
            fittedLayout = fittedLayout.withColumnCount(fittedLayout.columnCount - 1)
        }

        return fittedLayout
    }

    private func rowContentWidth(for itemWidths: [CGFloat]) -> CGFloat {
        let gaps = CGFloat(max(itemWidths.count - 1, 0)) * gridSpacing
        return itemWidths.reduce(CGFloat.zero, +) + gaps
    }

    func itemSize(forFrame frame: CGRect?) -> CGSize {
        let previewSize = previewSize(forFrame: frame)
        return CGSize(
            width: previewSize.width + itemPadding * 2,
            height: previewSize.height + itemChromeHeight
        )
    }

    private func normalizedAspectRatio(for frame: CGRect?) -> CGFloat {
        guard let frame,
              frame.width > 0,
              frame.height > 0,
              frame.width.isFinite,
              frame.height.isFinite
        else {
            return Self.referenceAspectRatio
        }
        return frame.width / frame.height
    }

    func withColumnCount(_ count: Int) -> WindowSwitcherThumbnailLayout {
        let normalizedCount = min(max(count, 1), Self.maximumColumnCount)
        return WindowSwitcherThumbnailLayout(
            overlayWidth: Self.overlayWidth(
                columnCount: normalizedCount,
                maxColumnWidth: maxColumnWidth,
                gridSpacing: gridSpacing
            ),
            columnCount: normalizedCount,
            minColumnWidth: minColumnWidth,
            maxColumnWidth: maxColumnWidth,
            gridSpacing: gridSpacing,
            previewHeight: previewHeight,
            fallbackIconSize: fallbackIconSize,
            itemPadding: itemPadding,
            titleFontSize: titleFontSize,
            subtitleFontSize: subtitleFontSize,
            titleBlockHeight: titleBlockHeight,
            itemCornerRadius: itemCornerRadius,
            previewCornerRadius: previewCornerRadius
        )
    }

    private static func overlayWidth(
        columnCount: Int,
        maxColumnWidth: CGFloat,
        gridSpacing: CGFloat
    ) -> CGFloat {
        let gaps = CGFloat(max(columnCount - 1, 0)) * gridSpacing
        return CGFloat(columnCount) * maxColumnWidth + gaps + cardHorizontalPadding
    }
}

private extension Array {
    func chunked(maxSize: Int) -> [[Element]] {
        guard maxSize > 0 else {
            return [self]
        }

        return stride(from: startIndex, to: endIndex, by: maxSize).map { start in
            let end = index(start, offsetBy: maxSize, limitedBy: endIndex) ?? endIndex
            return Array(self[start..<end])
        }
    }
}
