import CoreGraphics
import Foundation

/// macOS rejects a whole display transaction with `kCGErrorIllegalArgument` (1001)
/// as soon as it holds an enabled-state write that changes nothing: switching
/// on an online display, switching off an offline one, or addressing the stale
/// ID of an unplugged monitor. Origins and mirroring in the same transaction
/// are then lost too, so only real changes are written.
enum DisplayEnabledStateWrite {
    static func isRequired(isEnabled: Bool, isOnline: Bool) -> Bool {
        isEnabled != isOnline
    }

    /// A required switch-on that macOS rejects as an illegal argument while
    /// the ID stays offline has no monitor plugged in behind it any more.
    static func isRejectedAsNotConnected(_ error: Error, isOnline: Bool) -> Bool {
        guard !isOnline, case NativeDisplayError.configurationFailed(.illegalArgument) = error else {
            return false
        }
        return true
    }

    /// Displays to unmirror so `displayID` becomes an independent workspace:
    /// itself when it mirrors another display, and every display mirroring it.
    static func mirrorPartners(
        of displayID: CGDirectDisplayID,
        onlineDisplays: [CGDirectDisplayID],
        mirrorSource: (CGDirectDisplayID) -> CGDirectDisplayID
    ) -> [CGDirectDisplayID] {
        onlineDisplays.filter { candidate in
            let source = mirrorSource(candidate)
            return candidate == displayID ? source != kCGNullDirectDisplay : source == displayID
        }
    }
}

extension NativeDisplayClient {
    func prepareDisplaysForIndependentConfiguration(_ onlineDisplays: [CGDirectDisplayID]) throws {
        // Online displays are already switched on; switching them on again
        // would make macOS reject the transaction (see DisplayEnabledStateWrite).
        try commitDisplayPreparation { config in
            for displayID in onlineDisplays
                where CGDisplayIsInMirrorSet(displayID) != 0 &&
                CGDisplayMirrorsDisplay(displayID) != kCGNullDirectDisplay {
                try unmirrorDisplay(displayID, in: config)
            }
        }
    }

    func commitDisplayPreparation(
        configure: (CGDisplayConfigRef) throws -> Void
    ) throws {
        var config: CGDisplayConfigRef?
        var error = CGBeginDisplayConfiguration(&config)
        guard error == .success, let config else {
            throw NativeDisplayError.configurationFailed(error)
        }

        do {
            try configure(config)
            error = CGCompleteDisplayConfiguration(config, .permanently)
            guard error == .success else {
                throw NativeDisplayError.configurationFailed(error)
            }
        } catch {
            CGCancelDisplayConfiguration(config)
            throw error
        }
    }

    func applyDisplayEnabledStateUntilConverges(
        _ displayID: CGDirectDisplayID,
        isEnabled: Bool,
        maximumAttempts: Int = 3
    ) throws {
        try DisplayConfigurationConvergencePolicy.run(
            maximumAttempts: maximumAttempts,
            retryDelay: 0.2,
            configure: {
                try commitDisplayPreparation { config in
                    try configureDisplayEnabled(displayID, isEnabled: isEnabled, in: config)
                    guard isEnabled else { return }
                    // A display switched back on often returns as a hardware
                    // mirror: online, but not a workspace of its own.
                    for mirroredID in try mirrorPartners(of: displayID) {
                        try unmirrorDisplay(mirroredID, in: config)
                    }
                }
            },
            validate: {
                try waitForDisplayEnabledState(displayID, isEnabled: isEnabled)
            },
            onFailure: { attempt, error in
                DisplayPilotLog.display.error(
                    "Display enabled state did not converge to \(isEnabled, privacy: .public) on attempt \(attempt, privacy: .public)/\(maximumAttempts, privacy: .public): \(PrivacyRedactor.redactSensitiveText(error.localizedDescription), privacy: .public)"
                )
            }
        )
    }

    func waitForDisplayEnabledState(
        _ displayID: CGDirectDisplayID,
        isEnabled: Bool,
        pollAttempts: Int = 25,
        pollInterval: TimeInterval = 0.1
    ) throws {
        var actualActiveDisplayIDs: Set<CGDirectDisplayID> = []

        for pollAttempt in 0..<pollAttempts {
            actualActiveDisplayIDs = Set(try activeDisplayIDs())
            let isActive = actualActiveDisplayIDs.contains(displayID)
            let isOnline = try onlineDisplayIDs().contains(displayID)
            guard isEnabled else {
                if !isActive && !isOnline { return }
                sleepBeforeNextPoll(pollAttempt, of: pollAttempts, interval: pollInterval)
                continue
            }

            let mirrorPartnerIDs = isOnline ? try mirrorPartners(of: displayID) : []
            let isMirrored = !mirrorPartnerIDs.isEmpty
            if isActive && isOnline && !isMirrored {
                return
            }
            // macOS does not resolve a hardware mirror on its own; hand back to
            // the caller's next attempt, which unmirrors it.
            if isMirrored && pollAttempt >= 4 {
                break
            }
            sleepBeforeNextPoll(pollAttempt, of: pollAttempts, interval: pollInterval)
        }

        throw NativeDisplayError.configurationDidNotConverge(
            expected: isEnabled ? [displayID] : [],
            actual: actualActiveDisplayIDs.sorted()
        )
    }

    func mirrorPartners(of displayID: CGDirectDisplayID) throws -> [CGDirectDisplayID] {
        DisplayEnabledStateWrite.mirrorPartners(
            of: displayID,
            onlineDisplays: try onlineDisplayIDs(),
            mirrorSource: CGDisplayMirrorsDisplay
        )
    }

    private func sleepBeforeNextPoll(_ pollAttempt: Int, of pollAttempts: Int, interval: TimeInterval) {
        if pollAttempt + 1 < pollAttempts {
            Thread.sleep(forTimeInterval: interval)
        }
    }
}
