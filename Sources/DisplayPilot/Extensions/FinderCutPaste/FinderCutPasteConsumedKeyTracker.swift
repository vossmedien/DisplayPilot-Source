import CoreGraphics
import Foundation

final class FinderCutPasteConsumedKeyTracker: @unchecked Sendable {
    private let lock = NSLock()
    private var keyCodes: Set<CGKeyCode> = []

    func markKeyDown(_ keyCode: CGKeyCode) {
        lock.lock()
        keyCodes.insert(keyCode)
        lock.unlock()
    }

    func consumeKeyUp(_ keyCode: CGKeyCode) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return keyCodes.remove(keyCode) != nil
    }

    func contains(_ keyCode: CGKeyCode) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return keyCodes.contains(keyCode)
    }

    func reset() {
        lock.lock()
        keyCodes.removeAll()
        lock.unlock()
    }
}
