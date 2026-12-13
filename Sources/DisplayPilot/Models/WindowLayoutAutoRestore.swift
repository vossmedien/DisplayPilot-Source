import Foundation

/// Why an automatic, topology-bound window layout restore was requested.
enum WindowLayoutAutoRestoreTrigger: String, Sendable {
    case launch
    case topologyChange
    case wake
    case unlock

    /// Sleep/wake and lock/unlock are discrete lifecycle events. They restore
    /// once even when the topology itself did not change, because macOS often
    /// leaves the windows on another display after the session resumes.
    var restoresUnchangedTopology: Bool {
        switch self {
        case .wake, .unlock:
            true
        case .launch, .topologyChange:
            false
        }
    }

    var isLifecycle: Bool {
        self == .wake || self == .unlock
    }

    /// A follow-up event must never displace a stronger, still running restore.
    /// A screen-parameter notification arrives right after wake and would
    /// otherwise cancel the wake restore and then skip the unchanged topology.
    var priority: Int {
        switch self {
        case .wake, .unlock: 3
        case .launch: 2
        case .topologyChange: 1
        }
    }
}

/// Bounded timing for the stability detection and the follow-up passes.
struct WindowLayoutAutoRestorePolicy: Equatable, Sendable {
    /// Monitors report themselves in several stages; only an arrangement that
    /// was observed unchanged for the required number of consecutive samples
    /// counts as stable.
    var sampleInterval: Duration = .milliseconds(220)
    var requiredStableSamples: Int = 2
    var maximumSampleCount: Int = 18
    /// Apps that are still launching only create their windows after the first
    /// pass. A bounded retry catches those windows without pulling back windows
    /// the user already placed.
    var missingWindowRetryAttempts: Int = 3
    var missingWindowRetryDelay: Duration = .milliseconds(1_400)

    static let standard = WindowLayoutAutoRestorePolicy()
}

/// Turns successive topology observations into a single "stable" verdict.
struct WindowLayoutTopologySettleTracker: Equatable, Sendable {
    let requiredStableSamples: Int
    private(set) var lastObservedKey: String?
    private(set) var stableSampleCount = 0

    init(requiredStableSamples: Int) {
        self.requiredStableSamples = max(requiredStableSamples, 0)
    }

    /// Returns true once the same non-nil topology key has been observed
    /// `requiredStableSamples` further times in a row.
    @discardableResult
    mutating func observe(_ key: String?) -> Bool {
        if key == lastObservedKey {
            stableSampleCount += 1
        } else {
            lastObservedKey = key
            stableSampleCount = 0
        }

        guard key != nil else { return false }
        return stableSampleCount >= requiredStableSamples
    }
}

/// What an automatic restore actually did, for the honest feedback message.
struct WindowLayoutAutoRestoreOutcome: Equatable, Sendable {
    enum Status: Equatable, Sendable {
        case restored
        case permissionMissing
        case failed
    }

    let status: Status
    let layoutName: String
    let restoredWindows: Int
    let missingWindows: Int
    let minimizedWindows: Int
    let unresolvedSpaces: Int

    var foundAllWindows: Bool {
        missingWindows == 0 && minimizedWindows == 0
    }

    var feedbackMessage: String {
        switch status {
        case .permissionMissing:
            return L10n.string(
                "windows.layout.autoRestore.permission",
                "Layout nicht wiederhergestellt: Bedienungshilfen-Zugriff fehlt."
            )
        case .failed:
            return L10n.format(
                "windows.layout.autoRestore.failed",
                "Layout „%@“ konnte nicht vollständig wiederhergestellt werden.",
                layoutName
            )
        case .restored:
            var message = L10n.format(
                "windows.layout.autoRestore.done",
                "Layout „%@“ wiederhergestellt (%d Fenster).",
                layoutName,
                restoredWindows
            )
            if minimizedWindows > 0 {
                message += " " + L10n.format(
                    "windows.layout.autoRestore.minimized",
                    "%d Fenster sind minimiert und bleiben unverändert.",
                    minimizedWindows
                )
            }
            if missingWindows > 0 {
                message += " " + L10n.format(
                    "windows.layout.autoRestore.missing",
                    "%d Fenster wurden nicht gefunden.",
                    missingWindows
                )
            }
            if unresolvedSpaces > 0 {
                message += " " + L10n.format(
                    "windows.layout.autoRestore.spaces",
                    "%d Fenster konnten nicht auf ihren Space verschoben werden.",
                    unresolvedSpaces
                )
            }
            return message
        }
    }

    var diagnosticsSummary: String {
        switch status {
        case .permissionMissing:
            return "Auto-restore skipped: Accessibility permission missing"
        case .failed:
            return "Auto-restore failed for the bound layout"
        case .restored:
            return "Auto-restore restored \(restoredWindows), missing \(missingWindows), minimized \(minimizedWindows), unresolved Spaces \(unresolvedSpaces)"
        }
    }
}
