import Foundation

extension WindowSwitcherCoordinator {
    func maybeTerminateAltTab(
        settings: WindowSwitcherSettings,
        keyboardHealth: WindowSwitcherKeyboardHealth
    ) {
        guard settings.isEnabled,
              keyboardHealth.isOperational,
              settings.replacesAltTab,
              settings.terminatesAltTabAfterRegistration,
              !didTerminateAltTabForCurrentLaunch
        else {
            return
        }

        if altTabManager.terminateRunningAltTab() {
            didTerminateAltTabForCurrentLaunch = true
            DiagnosticsEventStore.shared.recordInfo(
                source: "WindowSwitcher",
                message: L10n.string(
                    "windowSwitcher.altTab.terminated",
                    "Vorhandener Fensterwechsler wurde nach erfolgreicher DisplayPilot-Shortcut-Registrierung beendet."
                )
            )
        }
    }
}
