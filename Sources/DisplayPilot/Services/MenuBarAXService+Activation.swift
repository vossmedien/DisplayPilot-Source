import CoreGraphics

extension MenuBarAXService {
    func postClick(at point: CGPoint) throws {
        guard let mouseDown = CGEvent(
            mouseEventSource: nil,
            mouseType: .leftMouseDown,
            mouseCursorPosition: point,
            mouseButton: .left
        ), let mouseUp = CGEvent(
            mouseEventSource: nil,
            mouseType: .leftMouseUp,
            mouseCursorPosition: point,
            mouseButton: .left
        ) else {
            throw MenuBarControlError.eventCreationFailed
        }
        mouseDown.post(tap: .cghidEventTap)
        mouseUp.post(tap: .cghidEventTap)
    }
}

extension CGRect {
    var menuBarCenter: CGPoint {
        CGPoint(x: midX, y: midY)
    }
}
