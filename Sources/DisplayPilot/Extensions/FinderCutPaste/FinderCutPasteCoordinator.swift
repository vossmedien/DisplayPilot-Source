import Foundation

final class FinderCutPasteCoordinator: @unchecked Sendable {
    static let defaultCopyWindowNanoseconds: UInt64 = 350_000_000
    static let defaultTimeToLiveNanoseconds: UInt64 = 15_000_000_000

    private let lock = NSLock()
    private let clock: any FinderCutPasteMonotonicClock
    private let copyWindowNanoseconds: UInt64
    private let timeToLiveNanoseconds: UInt64
    private var machine = FinderCutPasteStateMachine()

    init(
        clock: any FinderCutPasteMonotonicClock = SystemFinderCutPasteMonotonicClock(),
        copyWindowNanoseconds: UInt64 = defaultCopyWindowNanoseconds,
        timeToLiveNanoseconds: UInt64 = defaultTimeToLiveNanoseconds
    ) {
        self.clock = clock
        self.copyWindowNanoseconds = copyWindowNanoseconds
        self.timeToLiveNanoseconds = timeToLiveNanoseconds
    }

    var state: FinderCutPasteState {
        withLock { machine.state }
    }

    func handle(
        action: FinderCutPasteUserAction,
        focus: FinderCutPasteFocusSnapshot,
        pasteboard: FinderCutPastePasteboardSnapshot
    ) -> FinderCutPasteDecision {
        withLock {
            let now = clock.nowNanoseconds()
            machine.expire(
                nowNanoseconds: now,
                copyWindowNanoseconds: copyWindowNanoseconds,
                timeToLiveNanoseconds: timeToLiveNanoseconds
            )
            switch action {
            case .copy, .escape:
                machine.cancel()
                return .passThrough
            case .cut:
                return machine.beginCut(
                    pasteboard: pasteboard,
                    focus: focus,
                    nowNanoseconds: now
                ) ? .synthesizeCopy : .passThrough
            case .paste:
                return machine.beginMove(
                    pasteboard,
                    focus: focus,
                    nowNanoseconds: now,
                    timeToLiveNanoseconds: timeToLiveNanoseconds
                ) ? .synthesizeMove : .passThrough
            case .other:
                return .passThrough
            }
        }
    }

    @discardableResult
    func resolveFinderCopy(
        _ snapshot: FinderCutPastePasteboardSnapshot,
        isFinalAttempt: Bool
    ) -> Bool {
        withLock {
            machine.resolveFinderCopy(
                snapshot,
                nowNanoseconds: clock.nowNanoseconds(),
                copyWindowNanoseconds: copyWindowNanoseconds,
                isFinalAttempt: isFinalAttempt
            )
        }
    }

    func observePasteboard(_ snapshot: FinderCutPastePasteboardSnapshot) {
        withLock {
            let now = clock.nowNanoseconds()
            machine.observePasteboard(
                snapshot,
                nowNanoseconds: now,
                copyWindowNanoseconds: copyWindowNanoseconds
            )
            machine.expire(
                nowNanoseconds: now,
                copyWindowNanoseconds: copyWindowNanoseconds,
                timeToLiveNanoseconds: timeToLiveNanoseconds
            )
        }
    }

    func finishMove() {
        withLock { machine.finishMove() }
    }

    func cancel() {
        withLock { machine.cancel() }
    }

    private func withLock<T>(_ operation: () -> T) -> T {
        lock.lock()
        defer { lock.unlock() }
        return operation()
    }
}
