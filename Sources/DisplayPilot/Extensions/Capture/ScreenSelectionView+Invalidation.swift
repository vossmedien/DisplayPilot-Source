import AppKit

extension ScreenSelectionView {
    func invalidateSelectionTransition(from previous: CGRect?, to current: CGRect?) {
        let oldRect = visible(previous)
        let newRect = visible(current)
        difference(oldRect, removing: newRect).forEach(setNeedsDisplay)
        difference(newRect, removing: oldRect).forEach(setNeedsDisplay)
        borderRects(for: oldRect).forEach(setNeedsDisplay)
        borderRects(for: newRect).forEach(setNeedsDisplay)
        [oldRect, newRect].compactMap(dimensionRect).forEach(setNeedsDisplay)
    }

    private func visible(_ rect: CGRect?) -> CGRect {
        guard let rect, !rect.isNull else { return .zero }
        return rect.standardized.intersection(bounds)
    }

    private func difference(_ rect: CGRect, removing other: CGRect) -> [CGRect] {
        guard rect.width > 0, rect.height > 0 else { return [] }
        let overlap = rect.intersection(other)
        guard !overlap.isNull, overlap.width > 0, overlap.height > 0 else { return [rect] }
        return [
            CGRect(x: rect.minX, y: rect.minY, width: rect.width, height: overlap.minY - rect.minY),
            CGRect(x: rect.minX, y: overlap.maxY, width: rect.width, height: rect.maxY - overlap.maxY),
            CGRect(x: rect.minX, y: overlap.minY, width: overlap.minX - rect.minX, height: overlap.height),
            CGRect(x: overlap.maxX, y: overlap.minY, width: rect.maxX - overlap.maxX, height: overlap.height)
        ].filter { $0.width > 0 && $0.height > 0 }
    }

    private func borderRects(for rect: CGRect) -> [CGRect] {
        guard rect.width > 0, rect.height > 0 else { return [] }
        let width: CGFloat = 4
        return [
            CGRect(x: rect.minX - width, y: rect.minY - width, width: rect.width + width * 2, height: width * 2),
            CGRect(x: rect.minX - width, y: rect.maxY - width, width: rect.width + width * 2, height: width * 2),
            CGRect(x: rect.minX - width, y: rect.minY, width: width * 2, height: rect.height),
            CGRect(x: rect.maxX - width, y: rect.minY, width: width * 2, height: rect.height)
        ].map { $0.intersection(bounds) }
    }

    private func dimensionRect(for rect: CGRect) -> CGRect? {
        guard rect.width >= 40, rect.height >= 22 else { return nil }
        return CGRect(x: rect.midX - 90, y: rect.midY - 18, width: 180, height: 36).intersection(bounds)
    }
}
