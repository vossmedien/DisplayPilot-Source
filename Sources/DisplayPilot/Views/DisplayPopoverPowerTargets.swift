import Foundation

extension DisplayPopoverView {
    var powerTargets: [PowerDisplayTarget] {
        dimmingStore.displays
            .filter { !$0.isBuiltIn }
            .map(powerTarget(for:))
    }

    func powerTarget(for display: DimmableDisplay) -> PowerDisplayTarget {
        if display.isLGDisplay {
            return lgPowerTarget(for: display)
        }

        if let managedDisplay = display.managedExternalDisplay {
            return managedPowerTarget(for: display, managedDisplay: managedDisplay)
        }

        return genericPowerTarget(for: display)
    }

    func lgPowerTarget(for display: DimmableDisplay) -> PowerDisplayTarget {
        PowerDisplayTarget(
            id: "lg-configured",
            title: display.name,
            symbolName: "tv",
            backendTitle: "webOS/WOL",
            status: activationStatus(for: .lg),
            onTitle: L10n.string("power.on", "An"),
            offTitle: L10n.string("power.off", "Aus"),
            isOnDisabled: false,
            onWorkingID: inputSwitchStore.lgPowerWorkingID(isOn: true),
            offWorkingID: inputSwitchStore.lgPowerWorkingID(isOn: false),
            onPower: { isOn in
                setKnownDisplayPower(.lg, isOn: isOn, backend: .lgWebOS) {
                    inputSwitchStore.setConfiguredLGPower(isOn: isOn)
                }
            }
        )
    }

    func managedPowerTarget(
        for display: DimmableDisplay,
        managedDisplay: ManagedExternalDisplay
    ) -> PowerDisplayTarget {
        let usesPhysicalPower = inputSwitchStore.usesPhysicalPower(for: display)
        let strategy = inputSwitchStore.physicalPowerStrategy(for: display)
        return PowerDisplayTarget(
            id: "known-\(managedDisplay.rawValue)",
            title: display.name,
            symbolName: managedDisplay.symbolName,
            backendTitle: usesPhysicalPower ? strategy.title : L10n.string("power.backend.macOS", "macOS"),
            status: activationStatus(for: managedDisplay),
            onTitle: managedPowerOnTitle(usesPhysicalPower: usesPhysicalPower, strategy: strategy),
            offTitle: usesPhysicalPower ? L10n.string("power.off", "Aus") : L10n.string("power.deactivate", "Inaktiv"),
            isOnDisabled: false,
            onWorkingID: inputSwitchStore.powerWorkingID(for: display, isOn: true),
            offWorkingID: inputSwitchStore.powerWorkingID(for: display, isOn: false),
            onPower: { isOn in
                runManagedPowerCommand(
                    display,
                    managedDisplay: managedDisplay,
                    isOn: isOn,
                    usesPhysicalPower: usesPhysicalPower,
                    strategy: strategy
                )
            }
        )
    }

    func genericPowerTarget(for display: DimmableDisplay) -> PowerDisplayTarget {
        let usesPhysicalPower = inputSwitchStore.usesPhysicalPower(for: display)
        let strategy = inputSwitchStore.physicalPowerStrategy(for: display)
        return PowerDisplayTarget(
            id: "ddc-\(display.id)",
            title: display.name,
            symbolName: "display",
            backendTitle: usesPhysicalPower ? strategy.title : L10n.string("power.backend.macOS", "macOS"),
            status: activationStatus(for: display),
            onTitle: usesPhysicalPower ? L10n.string("power.on", "An") : L10n.string("power.activate", "Aktiv"),
            offTitle: usesPhysicalPower ? L10n.string("power.off", "Aus") : L10n.string("power.deactivate", "Inaktiv"),
            isOnDisabled: false,
            onWorkingID: inputSwitchStore.powerWorkingID(for: display, isOn: true),
            offWorkingID: inputSwitchStore.powerWorkingID(for: display, isOn: false),
            onPower: { isOn in
                if usesPhysicalPower {
                    inputSwitchStore.setPower(display, isOn: isOn, strategy: strategy)
                } else {
                    store.setExternalDisplayKey(DisplayConnection.key(for: display), isActive: isOn)
                }
            }
        )
    }

    func managedPowerOnTitle(
        usesPhysicalPower: Bool,
        strategy: DDCPhysicalPowerStrategy
    ) -> String {
        usesPhysicalPower && strategy != .powerButtonOff
            ? L10n.string("power.on", "An")
            : L10n.string("power.activate", "Aktiv")
    }
}
