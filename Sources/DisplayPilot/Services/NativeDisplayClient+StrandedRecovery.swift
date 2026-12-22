import CoreGraphics
import Foundation

/// Displays DisplayPilot switched off itself. Kept across launches because the
/// display configuration it writes is permanent.
enum SwitchedOffDisplayLedger {
    private static let key = "displayPilot.display.switchedOffByApp"

    static func displayIDs(in defaults: UserDefaults = .standard) -> Set<CGDirectDisplayID> {
        Set((defaults.array(forKey: key) as? [Int] ?? []).compactMap(CGDirectDisplayID.init(exactly:)))
    }

    static func record(_ displayID: CGDirectDisplayID, isEnabled: Bool, in defaults: UserDefaults = .standard) {
        var ids = displayIDs(in: defaults)
        if isEnabled { ids.remove(displayID) } else { ids.insert(displayID) }
        defaults.set(ids.map(Int.init).sorted(), forKey: key)
    }
}

enum StrandedDisplayRecoveryPolicy {
    struct OnlineDisplay {
        let isActive: Bool
        let isAsleep: Bool
    }

    /// Displays to try, in order, until one is on. Empty while any display is
    /// usable or merely asleep, and when nothing was switched off by the app.
    static func candidates(
        online: [OnlineDisplay],
        switchedOffByApp: Set<CGDirectDisplayID>,
        switchedOff: [DisabledDisplay],
        isLidClosed: Bool
    ) -> [DisabledDisplay] {
        guard !switchedOffByApp.isEmpty, !online.contains(where: { $0.isActive || $0.isAsleep }) else { return [] }
        let usable = switchedOff.filter { !($0.hardwareIdentity.isBuiltIn && isLidClosed) }
        return usable.filter(\.hardwareIdentity.isBuiltIn) + usable.filter { !$0.hardwareIdentity.isBuiltIn }
    }
}

extension NativeDisplayClient {
    @discardableResult
    func recoverStrandedDisplays() -> Bool {
        let switchedOffByApp = SwitchedOffDisplayLedger.displayIDs()
        guard !switchedOffByApp.isEmpty else { return false }
        // Listing no online display at all is reported as an error.
        let onlineIDs = (try? onlineDisplayIDs()) ?? []
        let activeIDs = Set((try? activeDisplayIDs()) ?? [])
        let candidates = StrandedDisplayRecoveryPolicy.candidates(
            online: onlineIDs.map { .init(isActive: activeIDs.contains($0), isAsleep: CGDisplayIsAsleep($0) != 0) },
            switchedOffByApp: switchedOffByApp,
            switchedOff: switchedOffDisplayCandidates(onlineDisplays: onlineIDs),
            isLidClosed: Self.isBuiltInLidClosed()
        )
        for display in candidates {
            do {
                try switchOnDisplay(display.displayID)
                DisplayPilotLog.display.info("Switched a display back on because none was active")
                return true
            } catch {
                DisplayPilotLog.display.error(
                    "Could not switch a display back on: \(PrivacyRedactor.redactSensitiveText(error.localizedDescription), privacy: .public)"
                )
            }
        }
        return false
    }
}
