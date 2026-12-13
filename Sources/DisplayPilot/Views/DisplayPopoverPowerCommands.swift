import Foundation

extension DisplayPopoverView {
    func runManagedPowerCommand(
        _ display: DimmableDisplay,
        managedDisplay: ManagedExternalDisplay,
        isOn: Bool,
        usesPhysicalPower: Bool,
        strategy: DDCPhysicalPowerStrategy
    ) {
        if usesPhysicalPower {
            let backend: KnownDisplayPowerBackend = strategy == .powerButtonOff
                ? .ddcPowerButtonOff
                : .ddcCI
            setKnownDisplayPower(managedDisplay, isOn: isOn, backend: backend) {
                inputSwitchStore.setPower(
                    display,
                    isOn: isOn,
                    strategy: strategy
                )
            }
        } else {
            setKnownDisplayPower(managedDisplay, isOn: isOn, backend: .macOSOnly)
        }
    }

    func setKnownDisplayPower(
        _ display: ManagedExternalDisplay,
        isOn: Bool,
        backend: KnownDisplayPowerBackend,
        performPowerCommand: (@MainActor () -> Void)? = nil
    ) {
        switch (backend, isOn) {
        case (.lgWebOS, true):
            performPowerCommand?()
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 2_500_000_000)
                store.setExternalDisplayHardwareEnabled(display, isEnabled: true)
                try? await Task.sleep(nanoseconds: 600_000_000)
                store.setExternalDisplay(display, isActive: true)
            }
        case (.ddcCI, true):
            store.setExternalDisplayHardwareEnabled(display, isEnabled: true)
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 700_000_000)
                performPowerCommand?()
                try? await Task.sleep(nanoseconds: 600_000_000)
                store.setExternalDisplay(display, isActive: true)
            }
        case (.lgWebOS, false):
            store.setExternalDisplay(display, isActive: false)
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 700_000_000)
                store.setExternalDisplayHardwareEnabled(display, isEnabled: false)
                try? await Task.sleep(nanoseconds: 300_000_000)
                performPowerCommand?()
            }
        case (.ddcCI, false):
            performPowerCommand?()
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 700_000_000)
                store.setExternalDisplayHardwareEnabled(display, isEnabled: false)
            }
        case (.ddcPowerButtonOff, true):
            store.setExternalDisplayHardwareEnabled(display, isEnabled: true)
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 700_000_000)
                store.setExternalDisplay(display, isActive: true)
                try? await Task.sleep(nanoseconds: 1_500_000_000)
                store.setExternalDisplayHardwareEnabled(display, isEnabled: true)
                try? await Task.sleep(nanoseconds: 700_000_000)
                store.setExternalDisplay(display, isActive: true)
            }
        case (.ddcPowerButtonOff, false):
            performPowerCommand?()
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 700_000_000)
                store.setExternalDisplayHardwareEnabled(display, isEnabled: false)
            }
        case (.macOSOnly, true):
            store.setExternalDisplayHardwareEnabled(display, isEnabled: true)
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 700_000_000)
                store.setExternalDisplay(display, isActive: true)
            }
        case (.macOSOnly, false):
            store.setExternalDisplay(display, isActive: false)
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 700_000_000)
                store.setExternalDisplayHardwareEnabled(display, isEnabled: false)
            }
        }
    }
}
