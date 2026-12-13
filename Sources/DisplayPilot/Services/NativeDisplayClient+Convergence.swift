import CoreGraphics
import Foundation

enum DisplayConfigurationConvergencePolicy {
    static func run(
        maximumAttempts: Int,
        retryDelay: TimeInterval,
        sleep: (TimeInterval) -> Void = Thread.sleep(forTimeInterval:),
        configure: () throws -> Void,
        validate: () throws -> Void,
        onFailure: (Int, Error) -> Void
    ) throws {
        precondition(maximumAttempts > 0)
        var lastError: Error?

        for attempt in 1...maximumAttempts {
            do {
                try configure()
                try validate()
                return
            } catch {
                lastError = error
                onFailure(attempt, error)
            }

            if attempt < maximumAttempts {
                sleep(retryDelay)
            }
        }

        throw lastError ?? NativeDisplayError.configurationDidNotConverge(expected: [], actual: [])
    }
}

extension NativeDisplayClient {
    struct DisplayConvergenceState: Equatable, Sendable {
        let activeDisplayIDs: Set<CGDirectDisplayID>
        let mirroredDisplayIDs: Set<CGDirectDisplayID>

        func matches(expectedActiveDisplayIDs: Set<CGDirectDisplayID>) -> Bool {
            activeDisplayIDs == expectedActiveDisplayIDs && mirroredDisplayIDs.isEmpty
        }
    }

    func applyUntilDisplayConfigurationConverges(
        expectedWorkspaceDisplayIDs: Set<CGDirectDisplayID>,
        onlineDisplays: [CGDirectDisplayID],
        operation: String,
        maximumAttempts: Int = 3,
        additionalValidation: (() throws -> Bool)? = nil,
        configure: () throws -> Void
    ) throws {
        try DisplayConfigurationConvergencePolicy.run(
            maximumAttempts: maximumAttempts,
            retryDelay: 0.25,
            configure: configure,
            validate: {
                try waitForWorkspaceDisplayIDs(
                    expectedWorkspaceDisplayIDs,
                    onlineDisplays: onlineDisplays,
                    operation: operation,
                    additionalValidation: additionalValidation
                )
            },
            onFailure: { attempt, error in
                DisplayPilotLog.display.error(
                    "Display configuration did not converge for \(operation, privacy: .public) on attempt \(attempt, privacy: .public)/\(maximumAttempts, privacy: .public): \(PrivacyRedactor.redactSensitiveText(error.localizedDescription), privacy: .public)"
                )
            }
        )
    }

    func waitForWorkspaceDisplayIDs(
        _ expectedWorkspaceDisplayIDs: Set<CGDirectDisplayID>,
        onlineDisplays: [CGDirectDisplayID],
        operation: String,
        pollAttempts: Int = 25,
        pollInterval: TimeInterval = 0.1,
        additionalValidation: (() throws -> Bool)? = nil
    ) throws {
        var actualState = DisplayConvergenceState(
            activeDisplayIDs: [],
            mirroredDisplayIDs: []
        )
        var lastReadError: Error?

        for pollAttempt in 0..<pollAttempts {
            do {
                actualState = try displayConvergenceState(onlineDisplays: onlineDisplays)
                let stateMatches = actualState.matches(expectedActiveDisplayIDs: expectedWorkspaceDisplayIDs)
                if stateMatches, try additionalValidation?() ?? true {
                    DisplayPilotLog.display.info(
                        "Display configuration converged for \(operation, privacy: .public) after \(pollAttempt + 1, privacy: .public) read(s)"
                    )
                    return
                }
            } catch {
                lastReadError = error
            }

            if pollAttempt + 1 < pollAttempts {
                Thread.sleep(forTimeInterval: pollInterval)
            }
        }

        if actualState.activeDisplayIDs.isEmpty, let lastReadError {
            throw lastReadError
        }

        throw NativeDisplayError.configurationDidNotConverge(
            expected: expectedWorkspaceDisplayIDs.sorted(),
            actual: actualState.activeDisplayIDs.sorted()
        )
    }

    func displayConvergenceState(
        onlineDisplays: [CGDirectDisplayID]
    ) throws -> DisplayConvergenceState {
        let activeDisplaySet = Set(try activeDisplayIDs())
        let activeOnlineDisplayIDs = Set(onlineDisplays.filter(activeDisplaySet.contains))
        let mirroredDisplayIDs = Set(activeOnlineDisplayIDs.filter { displayID in
            CGDisplayIsInMirrorSet(displayID) != 0 ||
                CGDisplayMirrorsDisplay(displayID) != kCGNullDirectDisplay
        })
        return DisplayConvergenceState(
            activeDisplayIDs: activeOnlineDisplayIDs,
            mirroredDisplayIDs: mirroredDisplayIDs
        )
    }
}
