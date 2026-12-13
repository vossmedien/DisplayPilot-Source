import Foundation

/// Issues generation-bound permits for foreign-process AX work. Invalidating
/// the registry revokes every transaction that was already queued or running,
/// while a later, freshly authorized operation receives a new generation.
final class WindowTabGroupAXTransactionCancellationRegistry: @unchecked Sendable {
    private let lock = NSLock()
    private var generation: UInt64 = 0

    func makeCancellation() -> WindowTabGroupAXTransactionCancellation {
        lock.withLock {
            WindowTabGroupAXTransactionCancellation(
                registry: self,
                generation: generation
            )
        }
    }

    func cancelAll() {
        lock.withLock { generation &+= 1 }
    }

    fileprivate func isCurrent(_ candidate: UInt64) -> Bool {
        lock.withLock { generation == candidate }
    }
}

/// Bridges structured Task cancellation into the serial GCD workers used for
/// blocking foreign-process Accessibility calls. The worker cannot interrupt a
/// single AX call already inside macOS, but it checks between mutations and
/// rolls the transaction back before returning control to the caller.
final class WindowTabGroupAXTransactionCancellation: @unchecked Sendable {
    private let lock = NSLock()
    private let registry: WindowTabGroupAXTransactionCancellationRegistry
    private let generation: UInt64
    private var cancelled = false

    fileprivate init(
        registry: WindowTabGroupAXTransactionCancellationRegistry,
        generation: UInt64
    ) {
        self.registry = registry
        self.generation = generation
    }

    var isCancelled: Bool {
        lock.withLock { cancelled } || !registry.isCurrent(generation)
    }

    func cancel() {
        lock.withLock { cancelled = true }
    }

    func checkCancellation() throws {
        if isCancelled {
            throw CancellationError()
        }
    }
}
