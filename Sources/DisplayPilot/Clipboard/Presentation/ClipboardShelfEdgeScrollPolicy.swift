import CoreGraphics

enum ClipboardShelfEdgeScrollDirection: Hashable {
    case previous
    case next
}

struct ClipboardShelfEdgeScrollTarget: Hashable {
    var itemID: String
    var direction: ClipboardShelfEdgeScrollDirection
}

struct ClipboardShelfEdgeScrollPolicy {
    func direction(
        pointerX: CGFloat,
        viewportWidth: CGFloat,
        edgeInset: CGFloat = 72
    ) -> ClipboardShelfEdgeScrollDirection? {
        guard viewportWidth > 0, (0...viewportWidth).contains(pointerX) else { return nil }
        let effectiveInset = min(edgeInset, viewportWidth / 2)
        if pointerX <= effectiveInset { return .previous }
        if pointerX >= viewportWidth - effectiveInset { return .next }
        return nil
    }

    func direction(
        localPointer: CGPoint,
        itemFrame: CGRect,
        viewportWidth: CGFloat,
        edgeInset: CGFloat = 72
    ) -> ClipboardShelfEdgeScrollDirection? {
        guard viewportWidth > 0, itemFrame.width > 0 else { return nil }
        let visibleMinX = max(itemFrame.minX, 0)
        let visibleMaxX = min(itemFrame.maxX, viewportWidth)
        guard visibleMaxX > visibleMinX else { return nil }
        let pointerX = itemFrame.minX + localPointer.x
        guard (visibleMinX...visibleMaxX).contains(pointerX) else { return nil }
        let visibleMidX = (visibleMinX + visibleMaxX) / 2
        if visibleMinX <= edgeInset, pointerX <= visibleMidX { return .previous }
        if visibleMaxX >= viewportWidth - edgeInset, pointerX >= visibleMidX { return .next }
        return nil
    }

    func adjacentItem(
        after itemID: String,
        direction: ClipboardShelfEdgeScrollDirection,
        orderedItemIDs: [String]
    ) -> String? {
        guard let index = orderedItemIDs.firstIndex(of: itemID) else { return nil }
        switch direction {
        case .previous:
            guard index > orderedItemIDs.startIndex else { return nil }
            return orderedItemIDs[orderedItemIDs.index(before: index)]
        case .next:
            guard index < orderedItemIDs.index(before: orderedItemIDs.endIndex) else { return nil }
            return orderedItemIDs[orderedItemIDs.index(after: index)]
        }
    }

    func retainsScroll(
        direction: ClipboardShelfEdgeScrollDirection,
        pointerX: CGFloat,
        viewportWidth: CGFloat,
        edgeWidth: CGFloat = 160
    ) -> Bool {
        guard viewportWidth > 0, (0...viewportWidth).contains(pointerX) else { return false }
        let retainedWidth = min(edgeWidth, viewportWidth / 2)
        return switch direction {
        case .previous: pointerX <= retainedWidth
        case .next: pointerX >= viewportWidth - retainedWidth
        }
    }
}
