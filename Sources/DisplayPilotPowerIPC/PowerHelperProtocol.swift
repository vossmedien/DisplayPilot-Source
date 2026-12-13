import Foundation

/// Deliberately finite command vocabulary. No executable, path, shell or preference key crosses XPC.
@objc public protocol PowerHelperXPCProtocol {
    func perform(_ request: Data, withReply reply: @escaping (Data) -> Void)
}

public enum PowerHelperCommand: String, Codable, Sendable {
    case status, begin, renew, end, prepareForRemoval
}

public struct PowerSessionOptions: Codable, Equatable, Sendable {
    public var durationSeconds: TimeInterval?
    public var allowsBattery: Bool
    public var enablesLowPowerMode: Bool

    public init(durationSeconds: TimeInterval?, allowsBattery: Bool, enablesLowPowerMode: Bool) {
        self.durationSeconds = durationSeconds
        self.allowsBattery = allowsBattery
        self.enablesLowPowerMode = enablesLowPowerMode
    }

    public var isValid: Bool {
        durationSeconds.map { $0.isFinite && (60...86_400).contains($0) } ?? true
    }
}

public struct PowerHelperRequest: Codable, Sendable {
    public var version = 1
    public var command: PowerHelperCommand
    public var sessionID: UUID?
    public var options: PowerSessionOptions?
    /// Only an explicit extend action supplies this; a heartbeat never extends the chosen duration.
    public var extensionSeconds: TimeInterval?

    public init(
        command: PowerHelperCommand, sessionID: UUID? = nil,
        options: PowerSessionOptions? = nil, extensionSeconds: TimeInterval? = nil
    ) {
        self.command = command
        self.sessionID = sessionID
        self.options = options
        self.extensionSeconds = extensionSeconds
    }
}

public enum PowerHelperState: String, Codable, Sendable {
    case idle, active, restoring, unavailable
}

public enum PowerHelperFailure: String, Codable, Error, Sendable {
    case invalidRequest, unsupported, notLaptop, batteryPermissionRequired, batteryLow
    case thermalLimit, userSessionEnded, alreadyManaged, notSessionOwner, sessionExpired
    case appDisconnected, leaseExpired, settingsChanged, commandFailed, commandTimedOut
    case journalUnavailable, restorationPending, helperUnavailable, signatureInvalid
}

public struct PowerHelperSnapshot: Codable, Equatable, Sendable {
    public var state: PowerHelperState
    public var sessionID: UUID?
    public var endsAt: Date?
    public var leaseEndsAt: Date?
    public var lowPowerAvailable: Bool
    public var failure: PowerHelperFailure?

    public init(
        state: PowerHelperState, sessionID: UUID? = nil, endsAt: Date? = nil,
        leaseEndsAt: Date? = nil, lowPowerAvailable: Bool = false,
        failure: PowerHelperFailure? = nil
    ) {
        self.state = state
        self.sessionID = sessionID
        self.endsAt = endsAt
        self.leaseEndsAt = leaseEndsAt
        self.lowPowerAvailable = lowPowerAvailable
        self.failure = failure
    }
}

public enum PowerHelperLimits {
    public static let leaseSeconds: TimeInterval = 60
    public static let heartbeatSeconds: TimeInterval = 15
    public static let maximumMessageBytes = 4_096
    public static let minimumBatteryPercent = 20
}
