import Foundation

final class DisplayHardwareSessionSecurityGate: @unchecked Sendable {
    private let lock = NSLock()
    private var suspended = false

    var isSuspended: Bool {
        lock.lock()
        defer { lock.unlock() }
        return suspended
    }

    func suspend() {
        lock.lock()
        suspended = true
        lock.unlock()
    }

    func resume() {
        lock.lock()
        suspended = false
        lock.unlock()
    }
}
