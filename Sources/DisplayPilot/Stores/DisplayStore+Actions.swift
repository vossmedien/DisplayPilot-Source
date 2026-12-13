import Foundation

extension DisplayStore {
    func applySingleDisplay(displayID: UInt32) {
        if isWorking {
            DisplayPilotLog.display.info("Ignored single-display apply while another display task is running")
            return
        }

        DisplayPilotLog.display.info("Single-display apply requested")
        runDisplayTask(
            capturesDisplayLayout: false,
            requiresDisplayControlAccess: true,
            successMessage: { snapshot in
                Self.singleDisplaySuccessMessage(displayID: displayID, snapshot: snapshot)
            },
            validationError: { snapshot in
                Self.singleDisplayValidationError(displayID: displayID, snapshot: snapshot)
            }
        ) { controller in
            try controller.applySingleDisplay(displayID: displayID)
            return try controller.snapshot()
        }
    }

    func applyBuiltInDisplayOnly() {
        if isWorking {
            DisplayPilotLog.display.info("Ignored built-in display apply while another display task is running")
            return
        }

        DisplayPilotLog.display.info("Built-in display apply requested")
        runDisplayTask(
            capturesDisplayLayout: false,
            requiresDisplayControlAccess: true,
            successMessage: { snapshot in
                Self.builtInDisplayActionSuccessMessage(snapshot: snapshot)
            }
        ) { controller in
            try controller.applyBuiltInDisplayOnly()
            return try controller.snapshot()
        }
    }

    func togglePrimaryPreset() {
        let targetPreset = snapshot.state.isMirrored
            ? DisplayPreset.extendedWorkspace
            : DisplayPreset.builtInOnlyVisible

        apply(targetPreset)
    }

    func setExternalDisplay(_ display: ManagedExternalDisplay, isActive: Bool) {
        setExternalDisplayKey(display.identity.id, isActive: isActive, symbolName: display.symbolName)
    }

    func setExternalDisplay(_ display: DimmableDisplay, isActive: Bool) {
        setExternalDisplayKey(DisplayConnection.key(for: display), isActive: isActive)
    }

    func setExternalDisplayKey(_ displayKey: String, isActive: Bool, symbolName: String = "display") {
        // A switched-off display is offline, so a display-set preset cannot reach it.
        if isActive, let disabled = disabledDisplay(matchingKey: displayKey) {
            reactivateDisabledDisplay(disabled)
            return
        }
        var activeDisplayKeys = snapshot.activeExternalDisplayKeys
        if activeDisplayKeys.isEmpty, snapshot.displays.isEmpty {
            activeDisplayKeys = snapshot.state.activeExternalDisplays.map { displays in
                Set(displays.map(\.identity.id))
            } ?? Set(ManagedExternalDisplay.allCases.map(\.identity.id))
        }

        if isActive {
            activeDisplayKeys.insert(displayKey)
        } else {
            activeDisplayKeys.remove(displayKey)
        }

        apply(DisplayPreset.displaySetPreset(
            activeDisplayKeys: activeDisplayKeys,
            title: "",
            subtitle: "",
            symbolName: symbolName
        ))
    }

    func setExternalDisplayHardwareEnabled(_ display: ManagedExternalDisplay, isEnabled: Bool) {
        runDisplayTask(capturesDisplayLayout: false, requiresDisplayControlAccess: true) { controller in
            try controller.setDisplayEnabled(display, isEnabled: isEnabled)
        }
    }

    /// Matches the monitor-strip key, a known identity or a remembered UUID.
    func disabledDisplay(matchingKey key: String) -> DisabledDisplay? {
        let remembered = settingsStore.settings.displayLayoutsByTopology.values
            .flatMap(\.displays)
            .first { $0.displayKey == key && $0.hardwareIdentity != nil }?
            .hardwareIdentity
        return snapshot.disabledDisplays.first { display in
            display.id == key
                || display.knownIdentity?.id == key
                || remembered.map {
                    $0.vendorID == display.hardwareIdentity.vendorID && $0.productID == display.hardwareIdentity.productID
                } == true
        }
    }

    func reactivateDisabledDisplay(_ display: DisabledDisplay) {
        guard !isWorking else {
            DisplayPilotLog.display.info("Ignored display reactivation while another display task is running")
            return
        }

        // Like a hot-plug, a known topology gets its remembered arrangement and scaling back.
        runDisplayTask(
            capturesDisplayLayout: true,
            restoresRememberedLayout: true,
            requiresDisplayControlAccess: true,
            validationError: { snapshot in
                snapshot.disabledDisplays.contains { $0.displayID == display.displayID }
                    ? L10n.string("display.disabled.reactivateFailed", "Das Display konnte nicht wieder eingeschaltet werden.")
                    : nil
            }
        ) { controller in
            try controller.reactivateDisabledDisplay(display.displayID)
        }
    }

    func setDisplayHardwareEnabled(displayID: UInt32, isEnabled: Bool) {
        runDisplayTask(capturesDisplayLayout: false, requiresDisplayControlAccess: true) { controller in
            try controller.setDisplayEnabled(displayID, isEnabled: isEnabled)
        }
    }
}
