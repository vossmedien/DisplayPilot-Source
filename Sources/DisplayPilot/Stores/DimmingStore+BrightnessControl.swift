import Foundation

@MainActor
extension DimmingStore {
    func brightnessControl(for display: DimmableDisplay) -> DisplayBrightnessControl {
        DisplayBrightnessControl.resolve(
            nativeBrightness: hardwareStore.nativeBrightness(for: display),
            ddcControls: hardwareStore.ddcControls(for: display),
            softwareBrightness: visualBrightness(for: display.id)
        )
    }

    func brightnessControl(for displayID: UInt32) -> DisplayBrightnessControl? {
        guard let display = displays.first(where: { $0.id == displayID }) else {
            return nil
        }

        return brightnessControl(for: display)
    }

    func brightnessBackendTitle(for displayID: UInt32) -> String {
        if let display = displays.first(where: { $0.id == displayID }),
           DisplayHardwareStore.supportsNativeBrightness(for: display) {
            return L10n.string("hardware.nativeBrightness.short", "Hardware")
        }

        return brightnessControl(for: displayID)?.presentation.backendTitle
            ?? L10n.string("hardware.backend.softwareDimming", "Software-Abdunklung")
    }

    func usesHardwareBrightness(for displayID: UInt32) -> Bool {
        if let display = displays.first(where: { $0.id == displayID }),
           DisplayHardwareStore.supportsNativeBrightness(for: display) {
            return true
        }

        return brightnessControl(for: displayID)?.usesHardware ?? false
    }

    func hardwareBrightness(for display: DimmableDisplay) -> Double? {
        let control = brightnessControl(for: display)
        return control.usesHardware ? control.value : nil
    }

    func setHardwareBrightness(_ brightness: Double, for display: DimmableDisplay) -> Bool {
        guard hasDisplayControlAccess else { return false }
        if DisplayHardwareStore.supportsNativeBrightness(for: display) {
            hardwareStore.setNativeBrightness(brightness, for: display)
            return true
        }

        switch brightnessControl(for: display).backend {
        case .native:
            hardwareStore.setNativeBrightness(brightness, for: display)
            return true
        case .ddc, .software:
            return false
        }
    }
}
