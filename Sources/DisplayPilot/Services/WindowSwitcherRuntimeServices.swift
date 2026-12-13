import Foundation

@MainActor
protocol AltTabManaging {
    func terminateRunningAltTab() -> Bool
}

@MainActor
protocol WindowSwitcherKeyboardManaging: AnyObject {
    func update(settings: WindowSwitcherSettings) throws -> WindowSwitcherKeyboardHealth
    func refreshHealth() -> WindowSwitcherKeyboardHealth
    func stop()
    func setOverlayPresented(_ isPresented: Bool)
}

extension AltTabPreferenceImporter: AltTabManaging {}
extension WindowSwitcherKeyboardService: WindowSwitcherKeyboardManaging {}
