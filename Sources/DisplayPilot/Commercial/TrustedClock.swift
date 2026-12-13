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

enum TrustedClockError: Error, Equatable, Sendable {
    case invalidStoredAnchor
    case monotonicClockMovedBackward
    case wallClockRollback
    case persistenceFailed
}

protocol TrustedClockProviding: Sendable {
    func now() throws -> Date
    func peek() throws -> Date
    func advanceAnchor(to date: Date) throws
    func recover(withSignedServerTime date: Date) throws
}

final class TrustedClock: TrustedClockProviding, @unchecked Sendable {
    typealias WallNow = @Sendable () -> Date
    typealias MonotonicNow = @Sendable () -> TimeInterval

    private struct State {
        var anchor: Date?
        var sessionWallStart: Date
        var sessionMonotonicStart: TimeInterval
        var lastMonotonic: TimeInterval
        var isServerAnchored: Bool
        var error: TrustedClockError?
    }

    private let secureStore: any SecureSettingsStoring
    private let wallNow: WallNow
    private let monotonicNow: MonotonicNow
    private let rollbackTolerance: TimeInterval
    private let lock = NSLock()
    private var state: State

    init(
        secureStore: any SecureSettingsStoring,
        wallNow: @escaping WallNow = { Date() },
        monotonicNow: @escaping MonotonicNow = ContinuousSecondsClock.makeNow(),
        rollbackTolerance: TimeInterval = ProductPolicy.current.maximumFutureSkew
    ) {
        self.secureStore = secureStore
        self.wallNow = wallNow
        self.monotonicNow = monotonicNow
        self.rollbackTolerance = rollbackTolerance
        let wall = wallNow()
        let monotonic = monotonicNow()
        var anchor: Date?
        var initializationError: TrustedClockError?
        do {
            if let value = try secureStore.string(for: .commercialTrustedTimeAnchor) {
                guard let parsed = Self.parseDate(value) else {
                    throw TrustedClockError.invalidStoredAnchor
                }
                anchor = parsed
            }
        } catch let clockError as TrustedClockError {
            initializationError = clockError
        } catch {
            initializationError = .persistenceFailed
        }
        state = State(
            anchor: anchor,
            sessionWallStart: wall,
            sessionMonotonicStart: monotonic,
            lastMonotonic: monotonic,
            isServerAnchored: false,
            error: initializationError
        )
    }

    func now() throws -> Date {
        try evaluatedNow(persisting: true)
    }

    func peek() throws -> Date {
        try evaluatedNow(persisting: false)
    }

    private func evaluatedNow(persisting: Bool) throws -> Date {
        try lock.withLock {
            if let error = state.error { throw error }
            let wall = wallNow()
            let monotonic = monotonicNow()
            guard monotonic >= state.lastMonotonic else {
                if persisting { state.error = .monotonicClockMovedBackward }
                throw TrustedClockError.monotonicClockMovedBackward
            }
            if persisting { state.lastMonotonic = monotonic }
            let elapsed = monotonic - state.sessionMonotonicStart
            let projected = state.sessionWallStart.addingTimeInterval(elapsed)
            let floor = max(projected, state.anchor ?? projected)
            guard state.isServerAnchored || wall.addingTimeInterval(rollbackTolerance) >= floor else {
                if persisting { state.error = .wallClockRollback }
                throw TrustedClockError.wallClockRollback
            }
            let trusted = state.isServerAnchored ? floor : max(wall, floor)
            if persisting { try persistAnchorIfAdvanced(to: trusted) }
            return trusted
        }
    }

    func advanceAnchor(to date: Date) throws {
        try lock.withLock {
            if let error = state.error { throw error }
            try persistAnchorIfAdvanced(to: date)
        }
    }

    func recover(withSignedServerTime date: Date) throws {
        try lock.withLock {
            let monotonic = monotonicNow()
            state.sessionWallStart = date
            state.sessionMonotonicStart = monotonic
            state.lastMonotonic = monotonic
            state.isServerAnchored = true
            state.error = nil
            do {
                try secureStore.setString(Self.formatDate(date), for: .commercialTrustedTimeAnchor)
                state.anchor = date
            } catch {
                state.error = .persistenceFailed
                throw TrustedClockError.persistenceFailed
            }
        }
    }

    private func persistAnchorIfAdvanced(to date: Date) throws {
        guard state.anchor == nil || date > state.anchor! else { return }
        do {
            try secureStore.setString(Self.formatDate(date), for: .commercialTrustedTimeAnchor)
            state.anchor = date
        } catch {
            state.error = .persistenceFailed
            throw TrustedClockError.persistenceFailed
        }
    }

    private static func formatDate(_ date: Date) -> String {
        ISO8601DateFormatter().string(from: date)
    }

    private static func parseDate(_ value: String) -> Date? {
        ISO8601DateFormatter().date(from: value)
    }
}
