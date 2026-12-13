import Foundation

public enum CaptureStoragePolicyError: Error, Equatable, Sendable {
    case interruptionThresholdOutOfBounds
    case warningThresholdOutOfBounds
    case warningThresholdMustExceedInterruptionThreshold
}

public enum CaptureStorageLevel: String, Equatable, Sendable {
    case healthy
    case warning
    case critical
}

/// Bounded free-space policy used while a capture is active.
///
/// The interruption threshold intentionally leaves enough headroom to finish
/// the current media writer and atomically persist recovery metadata.
public struct CaptureStoragePolicy: Equatable, Sendable {
    public static let minimumInterruptionThresholdBytes: Int64 = 64 * 1_024 * 1_024
    public static let maximumWarningThresholdBytes: Int64 = 64 * 1_024 * 1_024 * 1_024
    public static let recorderDefault = CaptureStoragePolicy(
        uncheckedWarningThresholdBytes: 2 * 1_024 * 1_024 * 1_024,
        interruptionThresholdBytes: 1 * 1_024 * 1_024 * 1_024
    )

    public let warningThresholdBytes: Int64
    public let interruptionThresholdBytes: Int64

    public init(
        warningThresholdBytes: Int64,
        interruptionThresholdBytes: Int64
    ) throws {
        guard interruptionThresholdBytes >= Self.minimumInterruptionThresholdBytes,
              interruptionThresholdBytes < Self.maximumWarningThresholdBytes
        else { throw CaptureStoragePolicyError.interruptionThresholdOutOfBounds }
        guard warningThresholdBytes <= Self.maximumWarningThresholdBytes,
              warningThresholdBytes > Self.minimumInterruptionThresholdBytes
        else { throw CaptureStoragePolicyError.warningThresholdOutOfBounds }
        guard warningThresholdBytes > interruptionThresholdBytes else {
            throw CaptureStoragePolicyError.warningThresholdMustExceedInterruptionThreshold
        }
        self.warningThresholdBytes = warningThresholdBytes
        self.interruptionThresholdBytes = interruptionThresholdBytes
    }

    public func level(availableCapacityBytes: Int64) -> CaptureStorageLevel {
        let availableCapacityBytes = max(0, availableCapacityBytes)
        if availableCapacityBytes <= interruptionThresholdBytes { return .critical }
        if availableCapacityBytes <= warningThresholdBytes { return .warning }
        return .healthy
    }

    private init(
        uncheckedWarningThresholdBytes warningThresholdBytes: Int64,
        interruptionThresholdBytes: Int64
    ) {
        self.warningThresholdBytes = warningThresholdBytes
        self.interruptionThresholdBytes = interruptionThresholdBytes
    }
}

public struct CaptureStorageObservation: Equatable, Sendable {
    public let availableCapacityBytes: Int64
    public let level: CaptureStorageLevel
    public let shouldInterruptAndPreserveRecovery: Bool

    public init(
        availableCapacityBytes: Int64,
        level: CaptureStorageLevel,
        shouldInterruptAndPreserveRecovery: Bool
    ) {
        self.availableCapacityBytes = availableCapacityBytes
        self.level = level
        self.shouldInterruptAndPreserveRecovery = shouldInterruptAndPreserveRecovery
    }
}

/// Emits the destructive capture transition at most once per recording.
public actor CaptureStorageGuard {
    private let policy: CaptureStoragePolicy
    private var didRequestInterruption = false

    public init(policy: CaptureStoragePolicy = .recorderDefault) {
        self.policy = policy
    }

    public func observe(availableCapacityBytes: Int64) -> CaptureStorageObservation {
        let normalizedCapacity = max(0, availableCapacityBytes)
        let level = policy.level(availableCapacityBytes: normalizedCapacity)
        let shouldInterrupt = level == .critical && !didRequestInterruption
        if shouldInterrupt { didRequestInterruption = true }
        return CaptureStorageObservation(
            availableCapacityBytes: normalizedCapacity,
            level: level,
            shouldInterruptAndPreserveRecovery: shouldInterrupt
        )
    }

    public func interruptionWasRequested() -> Bool {
        didRequestInterruption
    }
}
