import Foundation

extension InputSwitchStore {
    func powerWorkingID(for display: DimmableDisplay, isOn: Bool) -> String {
        if DisplayIdentity.knownIdentity(for: display) == .lg {
            return lgPowerWorkingID(isOn: isOn)
        }

        return "power-\(powerStateID(for: display))-\(isOn ? "on" : "off")"
    }

    func powerWorkingID(for targetID: String, isOn: Bool) -> String {
        if targetID == Self.lgPowerStateID {
            return lgPowerWorkingID(isOn: isOn)
        }

        return "power-\(targetID)-\(isOn ? "on" : "off")"
    }

    func lgPowerWorkingID(isOn: Bool) -> String {
        "power-lg-\(isOn ? "on" : "off")"
    }

    func powerStateID(for display: DimmableDisplay) -> String {
        if DisplayIdentity.knownIdentity(for: display) == .lg {
            return Self.lgPowerStateID
        }

        return display.persistentID ?? "display-\(display.id)"
    }

    func powerStateID(for identity: DisplayIdentity) -> String {
        if identity.id == DisplayIdentity.lg.id {
            return Self.lgPowerStateID
        }

        return identity.id
    }

    func powerStateTitle(for targetID: String) -> String {
        let state = powerStateByTargetID[targetID] ?? .unknown
        return switch state {
        case .unknown:
            L10n.string("power.state.unknown", "Zuletzt: unbekannt")
        case .on:
            L10n.string("power.state.on", "Zuletzt: An")
        case .off:
            L10n.string("power.state.off", "Zuletzt: Aus")
        }
    }

    func capturedPowerStates(for displays: [DimmableDisplay]) -> [String: DisplayPowerCommandState] {
        var captured = powerStateByTargetID.filter { $0.value != .unknown }

        for display in displays where !display.isBuiltIn {
            let targetID = powerStateID(for: display)
            if captured[targetID] == nil {
                captured[targetID] = .on
            }
        }

        return captured
    }

    func usesPhysicalPower(for display: ManagedExternalDisplay) -> Bool {
        switch display {
        case .lg:
            true
        case .ultrawide:
            physicalPowerSettings(for: DisplayIdentity.ultrawide.id).usesPhysicalPower || ultrawideUsesPhysicalPower
        }
    }

    func physicalPowerStrategy(for display: ManagedExternalDisplay) -> DDCPhysicalPowerStrategy {
        switch display {
        case .lg:
            .standby
        case .ultrawide:
            physicalPowerSettings(for: DisplayIdentity.ultrawide.id).strategy
        }
    }

    func usesPhysicalPower(for display: DimmableDisplay) -> Bool {
        if DisplayIdentity.knownIdentity(for: display) == .lg {
            return true
        }

        return physicalPowerSettings(for: powerStateID(for: display)).usesPhysicalPower
    }

    func physicalPowerStrategy(for display: DimmableDisplay) -> DDCPhysicalPowerStrategy {
        physicalPowerSettings(for: powerStateID(for: display)).strategy
    }

    func setUsesPhysicalPower(_ isEnabled: Bool, for display: DimmableDisplay) {
        let targetID = powerStateID(for: display)
        var settings = physicalPowerSettings(for: targetID)
        settings.usesPhysicalPower = isEnabled
        setPhysicalPowerSettings(settings, for: targetID)

        if DisplayIdentity.knownIdentity(for: display) == .ultrawide {
            ultrawideUsesPhysicalPower = isEnabled
        }
    }

    func setPhysicalPowerStrategy(_ strategy: DDCPhysicalPowerStrategy, for display: DimmableDisplay) {
        let targetID = powerStateID(for: display)
        var settings = physicalPowerSettings(for: targetID)
        settings.strategy = strategy
        setPhysicalPowerSettings(settings, for: targetID)

        if DisplayIdentity.knownIdentity(for: display) == .ultrawide {
            ultrawidePhysicalPowerStrategy = strategy
        }
    }

    func setPowerState(_ state: DisplayPowerCommandState, for targetID: String) {
        guard powerStateByTargetID[targetID] != state else {
            return
        }

        powerStateByTargetID[targetID] = state
        savePowerStates()
    }

    private func savePowerStates() {
        settingsStore.updatePowerSettings { $0.stateByTargetID = powerStateByTargetID }
    }

    private func physicalPowerSettings(for targetID: String) -> DisplayPhysicalPowerSettings {
        physicalPowerByDisplayID[targetID] ?? DisplayPhysicalPowerSettings()
    }

    private func setPhysicalPowerSettings(_ settings: DisplayPhysicalPowerSettings, for targetID: String) {
        physicalPowerByDisplayID[targetID] = settings
        settingsStore.updatePowerSettings { $0.physicalPowerByDisplayID = physicalPowerByDisplayID }
    }
}
