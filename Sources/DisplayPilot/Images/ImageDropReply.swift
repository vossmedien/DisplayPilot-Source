import Foundation

/// Bridges Foundation's arbitrary completion queue and cancellation exactly once.
final class ImageDropReply: @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: CheckedContinuation<URL, Error>?
    private var progress: Progress?
    private var completed = false
    private var cancelled = false

    var isCancelled: Bool { lock.withLock { cancelled } }

    func install(_ continuation: CheckedContinuation<URL, Error>) {
        let shouldCancel = lock.withLock {
            if completed { return true }
            self.continuation = continuation
            return false
        }
        if shouldCancel { continuation.resume(throwing: CancellationError()) }
    }

    func attach(_ progress: Progress?) {
        let shouldCancel = lock.withLock { self.progress = progress; return cancelled }
        if shouldCancel { progress?.cancel() }
    }

    func finish(_ result: Result<URL, Error>) {
        let pending = lock.withLock { () -> CheckedContinuation<URL, Error>? in
            guard !completed else { return nil }
            completed = true
            let pending = continuation
            continuation = nil
            progress = nil
            return pending
        }
        pending?.resume(with: result)
    }

    func cancel() {
        let previous = lock.withLock { () -> Progress? in cancelled = true; return progress }
        previous?.cancel()
        finish(.failure(CancellationError()))
    }
}
