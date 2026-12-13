import Foundation

extension AlwaysAwakeStore {
    static func configurationAfterFailedApply(
        _ configuration: AlwaysAwakeSettings,
        isEnabled: Bool
    ) -> AlwaysAwakeSettings {
        var fallback = configuration
        fallback.isEnabled = isEnabled
        if !isEnabled {
            fallback.activeUntil = nil
            fallback.closedDisplayModeEnabled = false
        }
        return fallback
    }

    static func remainingSeconds(until date: Date?, now: Date) -> TimeInterval? {
        date.map { max(0, $0.timeIntervalSince(now)) }
    }
}
