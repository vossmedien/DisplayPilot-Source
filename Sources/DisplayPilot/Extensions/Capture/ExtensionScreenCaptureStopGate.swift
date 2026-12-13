import Foundation

final class ExtensionScreenCaptureStopGate: @unchecked Sendable {
    typealias Operation = (@escaping @Sendable () -> Void) -> Void

    private let lock = NSLock()
    private var continuation: CheckedContinuation<Bool, Never>?
    private var timeoutTimer: DispatchSourceTimer?
    private var isFinished = false

    func wait(timeout: TimeInterval, operation: Operation) async -> Bool {
        await withCheckedContinuation { continuation in
            lock.withLock {
                self.continuation = continuation
            }
            let timer = StrictDeadlineScheduler.schedule(after: timeout) { [weak self] in
                self?.finish(completed: false)
            }
            let shouldCancelTimer = lock.withLock { () -> Bool in
                guard !isFinished else { return true }
                timeoutTimer = timer
                return false
            }
            if shouldCancelTimer {
                timer.cancel()
            }
            operation { [weak self] in
                self?.finish(completed: true)
            }
        }
    }

    private func finish(completed: Bool) {
        let pending = lock.withLock { () -> (CheckedContinuation<Bool, Never>, DispatchSourceTimer?)? in
            guard !isFinished, let continuation else { return nil }
            isFinished = true
            self.continuation = nil
            defer { timeoutTimer = nil }
            return (continuation, timeoutTimer)
        }
        pending?.1?.cancel()
        pending?.0.resume(returning: completed)
    }
}
