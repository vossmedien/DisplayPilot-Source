import CoreGraphics
import Foundation

public enum SessionSecurityState: String, Equatable, Sendable {
    case active
    case locked
    case sleeping
    case terminating
}

public enum SessionSecurityEvent: Equatable, Sendable {
    case systemWillSleep
    case systemDidWake
    case sessionDidLock
    case sessionDidUnlock
    case applicationWillTerminate
}

public enum SessionSecurityActivationReason: Equatable, Sendable {
    case wake
    case unlock
}

public struct SessionSecurityFacts: Equatable, Sendable {
    public var isSystemAwake: Bool
    public var isUserSessionActive: Bool

    public init(isSystemAwake: Bool, isUserSessionActive: Bool) {
        self.isSystemAwake = isSystemAwake
        self.isUserSessionActive = isUserSessionActive
    }

    public static let active = SessionSecurityFacts(
        isSystemAwake: true,
        isUserSessionActive: true
    )

    public static var current: SessionSecurityFacts {
        guard let session = CGSessionCopyCurrentDictionary() as? [String: Any] else {
            return .init(isSystemAwake: true, isUserSessionActive: false)
        }
        let isOnConsole = session[kCGSessionOnConsoleKey as String] as? Bool ?? false
        let isLoginComplete = session[kCGSessionLoginDoneKey as String] as? Bool ?? false
        let isScreenLocked = session["CGSSessionScreenIsLocked"] as? Bool ?? false
        return .init(
            isSystemAwake: true,
            isUserSessionActive: isOnConsole && isLoginComplete && !isScreenLocked
        )
    }

    public var state: SessionSecurityState {
        if !isSystemAwake { return .sleeping }
        if !isUserSessionActive { return .locked }
        return .active
    }
}

public struct SessionSecurityClock: Sendable {
    let now: @Sendable () -> ContinuousClock.Instant
    let sleep: @Sendable (Duration) async throws -> Void

    public init(
        now: @escaping @Sendable () -> ContinuousClock.Instant,
        sleep: @escaping @Sendable (Duration) async throws -> Void
    ) {
        self.now = now
        self.sleep = sleep
    }

    public static let continuous: SessionSecurityClock = {
        let clock = ContinuousClock()
        return SessionSecurityClock(
            now: { clock.now },
            sleep: { duration in try await clock.sleep(for: duration) }
        )
    }()
}
