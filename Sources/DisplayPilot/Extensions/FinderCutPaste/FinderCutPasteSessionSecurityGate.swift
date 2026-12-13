import Foundation

final class FinderCutPasteSessionSecurityGate: @unchecked Sendable {
    static let shared = FinderCutPasteSessionSecurityGate()

    typealias Token = UUID

    private let lock = NSLock()
    private var suspended = false
    private var invalidators: [Token: @Sendable () -> Void] = [:]

    var isSuspended: Bool {
        lock.lock()
        defer { lock.unlock() }
        return suspended
    }

    func register(invalidator: @escaping @Sendable () -> Void) -> Token {
        let token = Token()
        lock.lock()
        invalidators[token] = invalidator
        let shouldInvalidate = suspended
        lock.unlock()
        if shouldInvalidate { invalidator() }
        return token
    }

    func unregister(_ token: Token) {
        lock.lock()
        invalidators[token] = nil
        lock.unlock()
    }

    func suspend() {
        lock.lock()
        suspended = true
        let callbacks = Array(invalidators.values)
        lock.unlock()
        callbacks.forEach { $0() }
    }

    func resume() {
        lock.lock()
        suspended = false
        lock.unlock()
    }
}
