import AppKit

enum ScreenSelectionCursorFactory {
    @MainActor
    static func make() -> NSCursor {
        let size = NSSize(width: 32, height: 32)
        let center = CGPoint(x: size.width / 2, y: size.height / 2)
        let image = NSImage(size: size, flipped: false) { _ in
            let path = crosshairPath(center: center)
            NSColor.black.withAlphaComponent(0.88).setStroke()
            path.lineWidth = 4
            path.stroke()
            NSColor.white.setStroke()
            path.lineWidth = 1.5
            path.stroke()

            let ringRect = CGRect(x: center.x - 5, y: center.y - 5, width: 10, height: 10)
            let ring = NSBezierPath(ovalIn: ringRect)
            NSColor.black.withAlphaComponent(0.88).setStroke()
            ring.lineWidth = 3
            ring.stroke()
            NSColor.controlAccentColor.setStroke()
            ring.lineWidth = 1.5
            ring.stroke()
            return true
        }
        image.isTemplate = false
        return NSCursor(image: image, hotSpot: center)
    }

    private static func crosshairPath(center: CGPoint) -> NSBezierPath {
        let path = NSBezierPath()
        addLine(to: path, from: CGPoint(x: 1, y: center.y), to: CGPoint(x: 10, y: center.y))
        addLine(to: path, from: CGPoint(x: 22, y: center.y), to: CGPoint(x: 31, y: center.y))
        addLine(to: path, from: CGPoint(x: center.x, y: 1), to: CGPoint(x: center.x, y: 10))
        addLine(to: path, from: CGPoint(x: center.x, y: 22), to: CGPoint(x: center.x, y: 31))
        return path
    }

    private static func addLine(to path: NSBezierPath, from start: CGPoint, to end: CGPoint) {
        path.move(to: start)
        path.line(to: end)
    }
}
