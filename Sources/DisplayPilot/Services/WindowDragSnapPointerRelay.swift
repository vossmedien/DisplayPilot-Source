import CoreGraphics
import Foundation

/// Hands pointer work from the tap's own thread to the main actor.
///
/// An idle main thread finishes within the budget, so the tab strip still moves
/// before the pointer event reaches the dragged window. A busy main thread only
/// costs that budget once: later drag samples pass through without waiting until
/// it has caught up, and the queued work runs afterwards in its original order.
final class WindowDragSnapPointerRelay: @unchecked Sendable {
    /// The undo baseline has to be read before the mouse-down is forwarded.
    static let mouseDownBudget: DispatchTimeInterval = .milliseconds(60)
    static let followBudget: DispatchTimeInterval = .milliseconds(8)

    private let lock = NSLock()
    private var outstanding = 0
    private var generation: UInt64 = 0

    var isCaughtUp: Bool { lock.withLock { outstanding == 0 } }

    /// Returns true when the work finished before the budget ran out. Work that
    /// starts after its event was already forwarded is told so through `isLate`.
    func deliver(
        budget: DispatchTimeInterval,
        waitsWhileBehind: Bool,
        work: @escaping @MainActor @Sendable (_ isLate: Bool) -> Void
    ) -> Bool {
        let (wasCaughtUp, startedGeneration) = lock.withLock {
            defer { outstanding += 1 }
            return (outstanding == 0, generation)
        }
        let waits = wasCaughtUp || waitsWhileBehind
        let delivery = Delivery(isAbandoned: !waits)
        DispatchQueue.main.async { [self] in
            if lock.withLock({ generation == startedGeneration }) {
                MainActor.assumeIsolated { work(delivery.isAbandoned) }
            }
            lock.withLock { outstanding -= 1 }
            delivery.finished.signal()
        }
        guard waits else { return false }
        if delivery.finished.wait(timeout: .now() + budget) == .success { return true }
        delivery.abandon()
        return false
    }

    /// Work queued by a stopped tap must not start a gesture afterwards.
    func invalidate() {
        lock.withLock { generation &+= 1 }
    }

    private final class Delivery: @unchecked Sendable {
        let finished = DispatchSemaphore(value: 0)
        private let lock = NSLock()
        private var abandoned: Bool

        init(isAbandoned: Bool) { abandoned = isAbandoned }

        var isAbandoned: Bool { lock.withLock { abandoned } }
        func abandon() { lock.withLock { abandoned = true } }
    }
}

/// The main actor works on its own copy, so an event that was already forwarded
/// is never touched from two threads.
struct WindowDragSnapPointerSample: @unchecked Sendable {
    let type: CGEventType
    let event: CGEvent
    let timestamp: TimeInterval
}

struct WindowDragSnapInputSnapshot: Equatable, Sendable {
    let isPointerGestureActive: Bool
    let flagsRawValue: UInt64
    let location: CGPoint?
}
