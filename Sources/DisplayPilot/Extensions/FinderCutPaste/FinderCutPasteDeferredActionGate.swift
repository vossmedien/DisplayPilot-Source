import Foundation

final class FinderCutPasteDeferredActionGate: @unchecked Sendable {
    struct Token: Equatable, Sendable {
        fileprivate let revision: UInt64
    }

    private let lock = NSLock()
    private var revision: UInt64 = 0
    private var isRunning = false

    func start() {
        lock.lock()
        revision &+= 1
        isRunning = true
        lock.unlock()
    }

    func stop() {
        lock.lock()
        revision &+= 1
        isRunning = false
        lock.unlock()
    }

    func invalidatePendingActions() {
        lock.lock()
        revision &+= 1
        lock.unlock()
    }

    func token() -> Token? {
        lock.lock()
        defer { lock.unlock() }
        return isRunning ? Token(revision: revision) : nil
    }

    func isValid(_ token: Token) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return isRunning && token.revision == revision
    }

    func performIfValid(_ token: Token, operation: () -> Void) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        guard isRunning, token.revision == revision else { return false }
        operation()
        return true
    }
}
