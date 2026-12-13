import AppKit

@MainActor
final class ScreenSelectionView: NSView {
    var mode: ScreenSelectionMode = .region
    var frozenImage: CGImage? {
        didSet { needsDisplay = true }
    }
    var onPointMoved: ((CGPoint) -> Void)?
    var onPointSelected: ((CGPoint) -> Void)?
    var onRegionSelected: ((CGRect) -> Void)?
    var onWindowSelected: ((ScreenSelectionWindowTarget) -> Void)?
    var windowCandidates: [ScreenSelectionWindowCandidate] = []
    var highlightedWindow: ScreenSelectionWindowCandidate?
    var onCancel: (() -> Void)?
    var onKeyboardMove: ((CGVector) -> Void)?

    private var trackingArea: NSTrackingArea?
    private var dragStart: CGPoint?
    private var dragCurrent: CGPoint?
    private var currentPoint: CGPoint?

    override var acceptsFirstResponder: Bool { true }
    override var isFlipped: Bool { false }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
        true
    }

    override func isAccessibilityElement() -> Bool { true }
    override func accessibilityRole() -> NSAccessibility.Role? { .group }
    override func accessibilityHelp() -> String? {
        mode == .region && !windowCandidates.isEmpty ? ScreenSelectionKeyHint.accessibilityText : nil
    }

    override func updateTrackingAreas() {
        if let trackingArea { removeTrackingArea(trackingArea) }
        let next = NSTrackingArea(
            rect: bounds,
            options: [.activeAlways, .mouseMoved, .mouseEnteredAndExited, .cursorUpdate, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(next)
        trackingArea = next
        super.updateTrackingAreas()
    }

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: ScreenSelectionCursorController.shared.cursor)
    }

    override func cursorUpdate(with event: NSEvent) {
        activateSelectionCursor()
    }

    override func mouseEntered(with event: NSEvent) {
        activateSelectionCursor()
    }

    override func mouseExited(with event: NSEvent) {
        activateSelectionCursor()
    }

    override func mouseMoved(with event: NSEvent) {
        activateSelectionCursor()
        let point = convert(event.locationInWindow, from: nil)
        updatePoint(point)
        updateWindowHighlight(at: point, flags: event.modifierFlags)
        if mode == .point {
            onPointMoved?(point)
        }
    }

    func prepare(for mode: ScreenSelectionMode) {
        self.mode = mode
        frozenImage = nil
        clearWindowSelection()
        dragStart = nil
        dragCurrent = nil
        currentPoint = nil
        needsDisplay = true
    }

    func updatePoint(_ point: CGPoint) {
        currentPoint = bounded(point)
    }

    func activateSelectionCursor() {
        ScreenSelectionCursorController.shared.reassert()
    }

    override func mouseDown(with event: NSEvent) {
        let point = bounded(convert(event.locationInWindow, from: nil))
        updatePoint(point)
        if mode == .region, event.modifierFlags.contains(.command), !windowCandidates.isEmpty {
            updateWindowHighlight(at: point, flags: event.modifierFlags)
            if let highlightedWindow { onWindowSelected?(highlightedWindow.target) }
            else { NSSound.beep() }
            return
        }
        highlightedWindow = nil
        switch mode {
        case .point:
            onPointSelected?(point)
        case .region:
            dragStart = point
            dragCurrent = point
            invalidateSelectionTransition(from: nil, to: selectionRect)
        }
    }

    override func mouseDragged(with event: NSEvent) {
        guard mode == .region, dragStart != nil else { return }
        let previous = selectionRect
        let point = bounded(convert(event.locationInWindow, from: nil))
        updatePoint(point)
        dragCurrent = point
        invalidateSelectionTransition(from: previous, to: selectionRect)
    }

    override func mouseUp(with event: NSEvent) {
        let end = bounded(convert(event.locationInWindow, from: nil))
        switch mode {
        case .point:
            break
        case .region:
            guard let dragStart else { return }
            let previous = selectionRect
            self.dragStart = nil
            dragCurrent = nil
            invalidateSelectionTransition(from: previous, to: nil)
            let rect = CGRect(
                x: min(dragStart.x, end.x),
                y: min(dragStart.y, end.y),
                width: abs(end.x - dragStart.x),
                height: abs(end.y - dragStart.y)
            )
            onRegionSelected?(rect)
        }
    }

    override func keyDown(with event: NSEvent) {
        switch event.keyCode {
        case 53:
            onCancel?()
        case 36, 76:
            if mode == .point, let currentPoint {
                onPointSelected?(currentPoint)
            }
        case 123, 124, 125, 126:
            guard mode == .point else { return super.keyDown(with: event) }
            let distance: CGFloat = event.modifierFlags.contains(.shift) ? 10 : 1
            let vector: CGVector
            switch event.keyCode {
            case 123: vector = CGVector(dx: -distance, dy: 0)
            case 124: vector = CGVector(dx: distance, dy: 0)
            case 125: vector = CGVector(dx: 0, dy: -distance)
            default: vector = CGVector(dx: 0, dy: distance)
            }
            onKeyboardMove?(vector)
        default:
            super.keyDown(with: event)
        }
    }

    override func flagsChanged(with event: NSEvent) {
        guard dragStart == nil, let window else { return }
        let point = convert(window.convertPoint(fromScreen: NSEvent.mouseLocation), from: nil)
        updateWindowHighlight(at: point, flags: event.modifierFlags)
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        if let frozenImage {
            NSImage(cgImage: frozenImage, size: bounds.size).draw(in: bounds)
        }
        switch mode {
        case .point:
            break
        case .region:
            drawRegionOverlay()
        }
    }

    var selectionRect: CGRect? {
        if let highlightedWindow { return highlightedWindow.localRect }
        guard let dragStart, let dragCurrent else { return nil }
        return CGRect(
            x: min(dragStart.x, dragCurrent.x),
            y: min(dragStart.y, dragCurrent.y),
            width: abs(dragCurrent.x - dragStart.x),
            height: abs(dragCurrent.y - dragStart.y)
        )
    }

    private func bounded(_ point: CGPoint) -> CGPoint {
        CGPoint(
            x: min(max(point.x, bounds.minX), bounds.maxX),
            y: min(max(point.y, bounds.minY), bounds.maxY)
        )
    }
}
