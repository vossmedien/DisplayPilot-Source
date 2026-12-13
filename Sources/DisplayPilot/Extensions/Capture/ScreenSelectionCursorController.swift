import AppKit

@MainActor
protocol ScreenSelectionCursorBackend {
    func activate(_ cursor: NSCursor)
    func reassert(_ cursor: NSCursor)
    func restore()
}

@MainActor
final class AppKitScreenSelectionCursorBackend: ScreenSelectionCursorBackend {
    func activate(_ cursor: NSCursor) {
        cursor.push()
    }

    func reassert(_ cursor: NSCursor) {
        cursor.set()
    }

    func restore() {
        NSCursor.pop()
    }
}

@MainActor
final class ScreenSelectionCursorController {
    static let shared = ScreenSelectionCursorController()

    let cursor: NSCursor
    private let backend: any ScreenSelectionCursorBackend
    private(set) var isActive = false

    init(
        cursor: NSCursor = ScreenSelectionCursorFactory.make(),
        backend: any ScreenSelectionCursorBackend = AppKitScreenSelectionCursorBackend()
    ) {
        self.cursor = cursor
        self.backend = backend
    }

    func begin() {
        guard !isActive else { return }
        backend.activate(cursor)
        isActive = true
    }

    func reassert() {
        guard isActive else { return }
        backend.reassert(cursor)
    }

    func end() {
        guard isActive else { return }
        backend.restore()
        isActive = false
    }
}
