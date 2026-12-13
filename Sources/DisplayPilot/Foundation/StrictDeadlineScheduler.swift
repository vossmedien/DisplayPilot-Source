import Dispatch
import Foundation

enum StrictDeadlineScheduler {
    private static let queue = DispatchQueue(
        label: "de.vossmedien.DisplayPilot.strict-deadlines",
        qos: .userInteractive
    )

    @discardableResult
    static func schedule(
        afterNanoseconds nanoseconds: UInt64,
        operation: @escaping @Sendable () -> Void
    ) -> DispatchSourceTimer {
        let timer = DispatchSource.makeTimerSource(flags: .strict, queue: queue)
        let clampedNanoseconds = Int(min(nanoseconds, UInt64(Int.max)))
        timer.schedule(
            deadline: .now() + .nanoseconds(clampedNanoseconds),
            leeway: .nanoseconds(0)
        )
        timer.setEventHandler {
            operation()
            timer.cancel()
        }
        timer.resume()
        return timer
    }

    @discardableResult
    static func schedule(
        after timeout: TimeInterval,
        operation: @escaping @Sendable () -> Void
    ) -> DispatchSourceTimer {
        let nanoseconds = UInt64(max(0, min(timeout * 1_000_000_000, Double(UInt64.max))))
        return schedule(afterNanoseconds: nanoseconds, operation: operation)
    }
}
