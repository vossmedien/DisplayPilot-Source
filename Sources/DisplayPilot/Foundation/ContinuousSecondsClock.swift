import Foundation

struct ContinuousSecondsClock: Sendable {
    private let clock: ContinuousClock
    private let origin: ContinuousClock.Instant

    init() {
        let clock = ContinuousClock()
        self.clock = clock
        origin = clock.now
    }

    func now() -> TimeInterval {
        let components = origin.duration(to: clock.now).components
        return TimeInterval(components.seconds) +
            (TimeInterval(components.attoseconds) / 1_000_000_000_000_000_000)
    }

    static func makeNow() -> @Sendable () -> TimeInterval {
        let source = ContinuousSecondsClock()
        return { source.now() }
    }
}
