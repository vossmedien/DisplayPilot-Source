import AppKit

extension ScreenSelectionView {
    func updateWindowHighlight(at point: CGPoint, flags: NSEvent.ModifierFlags) {
        let next = mode == .region && flags.contains(.command)
            ? windowCandidates.first { $0.localRect.contains(point) } : nil
        guard next != highlightedWindow else { return }
        let previous = highlightedWindow?.localRect
        highlightedWindow = next
        invalidateSelectionTransition(from: previous, to: next?.localRect)
    }

    func clearWindowSelection() {
        windowCandidates = []
        highlightedWindow = nil
    }
}
