import Foundation

protocol FinderCutPasteMonotonicClock: Sendable {
    func nowNanoseconds() -> UInt64
}

struct SystemFinderCutPasteMonotonicClock: FinderCutPasteMonotonicClock {
    func nowNanoseconds() -> UInt64 {
        DispatchTime.now().uptimeNanoseconds
    }
}

protocol FinderCutPasteDeadlineScheduling: Sendable {
    func schedule(afterNanoseconds: UInt64, action: @escaping @Sendable () -> Void)
}

struct DispatchFinderCutPasteDeadlineScheduler: FinderCutPasteDeadlineScheduling {
    func schedule(afterNanoseconds: UInt64, action: @escaping @Sendable () -> Void) {
        let boundedDelay = min(afterNanoseconds, UInt64(Int.max))
        DispatchQueue.global(qos: .userInitiated).asyncAfter(
            deadline: .now() + .nanoseconds(Int(boundedDelay)),
            execute: action
        )
    }
}

enum FinderCutPasteTime {
    static func isWithin(now: UInt64, start: UInt64, duration: UInt64) -> Bool {
        now >= start && now - start <= duration
    }

    static func adding(_ duration: UInt64, to instant: UInt64) -> UInt64 {
        let (result, overflow) = instant.addingReportingOverflow(duration)
        return overflow ? .max : result
    }
}
