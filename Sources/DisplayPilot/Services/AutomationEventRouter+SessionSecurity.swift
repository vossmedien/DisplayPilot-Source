import Foundation

@MainActor
extension AutomationEventRouter {
    func beginSessionSecuritySuspension() {
        guard !isSessionSecuritySuspended else {
            if activatesAfterSessionSecurity {
                resumesAfterSessionSecurity = true
                activatesAfterSessionSecurity = false
            }
            return
        }
        resumesAfterSessionSecurity = isStarted
        isStarted = false
        isSessionSecuritySuspended = true
        deactivateObservers()
        systemHealthStore?.setAutomationDemand([])
        lastCursorDisplayID = nil
        lastFocusedWindowKey = nil
        lastNetworkSSID = nil
        lastPowerSource = nil
        lastScheduleMinuteKey = nil
        lastSystemHealthSnapshot = nil
    }

    func suspendForSessionSecurity() async {
        beginSessionSecuritySuspension()
    }

    func purgeForSessionSecurity() async {
        await suspendForSessionSecurity()
        deactivateObservers()
        lastCursorDisplayID = nil
        lastFocusedWindowKey = nil
        lastNetworkSSID = nil
        lastPowerSource = nil
        lastScheduleMinuteKey = nil
        lastSystemHealthSnapshot = nil
    }

    func prepareSessionSecurityResume(allowingRuntime: Bool) async {
        guard isSessionSecuritySuspended else { return }
        activatesAfterSessionSecurity = resumesAfterSessionSecurity && allowingRuntime
        resumesAfterSessionSecurity = false
    }

    func activateAfterSessionSecurity() {
        guard isSessionSecuritySuspended else { return }
        let shouldResume = activatesAfterSessionSecurity
        activatesAfterSessionSecurity = false
        isSessionSecuritySuspended = false
        if shouldResume { start() }
    }
}
