import Foundation

extension AlwaysAwakeStore {
    var quickActionTitle: String {
        guard isEnabled else {
            return L10n.string("popover.quick.awake", "Wach halten")
        }
        guard let remainingSeconds else {
            return L10n.string("alwaysAwake.duration.indefinite.short", "Unbegrenzt")
        }
        return Self.compactDuration(remainingSeconds)
    }

    var activeStatusTitle: String {
        guard configuration.closedDisplayModeEnabled else {
            return quickActionTitle
        }
        return L10n.format(
            "alwaysAwake.closedDisplay.active.remaining",
            "Zuklappmodus · %@",
            quickActionTitle
        )
    }

    static func closedDisplayError(for readiness: ClosedDisplayReadiness) -> String {
        if !readiness.isMacLaptop {
            return L10n.string(
                "alwaysAwake.closedDisplay.error.notLaptop",
                "Der Zuklappmodus ist nur auf einem MacBook verfügbar."
            )
        }
        if readiness.externalDisplayCount == 0 {
            return L10n.string(
                "alwaysAwake.closedDisplay.error.noDisplay",
                "Verbinde zuerst mindestens ein externes Display."
            )
        }
        return L10n.string(
            "alwaysAwake.closedDisplay.error.noPower",
            "Verbinde das MacBook mit einer Stromquelle."
        )
    }

    private static func compactDuration(_ seconds: TimeInterval) -> String {
        let minutes = max(1, Int(ceil(seconds / 60)))
        if minutes < 60 {
            return L10n.format("alwaysAwake.remaining.minutes", "%d Min.", minutes)
        }
        let hours = Int(ceil(Double(minutes) / 60))
        return L10n.format("alwaysAwake.remaining.hours", "%d Std.", hours)
    }
}
