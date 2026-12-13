import Foundation

extension WorkspaceProfileStore {
    func apply(
        _ profile: WorkspaceProfile,
        displayStore: DisplayStore,
        inputSwitchStore: InputSwitchStore,
        dimmingStore: DimmingStore,
        scalingStore: DisplayScalingStore,
        windowLayoutStore: WindowLayoutStore? = nil,
        alwaysAwakeStore: AlwaysAwakeStore? = nil,
        windowSwitcherStore: WindowSwitcherStore? = nil,
        refreshDisplays: @escaping () -> Void
    ) {
        let profileInterval = DisplayPilotPerformanceTracer.begin("Profile-Apply", budgetMilliseconds: 100)
        defer { DisplayPilotPerformanceTracer.end(profileInterval) }
        let startedAt = DisplayPerformanceTimer.now()
        lastMessage = nil
        lastError = nil
        var appliedSections = 0
        var missingSections: [String] = []
        DisplayPilotLog.performance.info("Profile-Apply start")
        defer {
            let elapsed = DisplayPerformanceTimer.formattedElapsedMilliseconds(since: startedAt)
            DisplayPilotLog.performance.info("Profile-Apply completed sections: \(appliedSections, privacy: .public), missing: \(missingSections.count, privacy: .public), elapsed: \(elapsed, privacy: .public) ms")
        }

        if let displayPresetID = profile.displayPresetID {
            if let preset = DisplayPreset.preset(withID: displayPresetID) {
                displayStore.apply(preset)
                appliedSections += 1
            } else {
                missingSections.append(L10n.string("workspace.summary.layout", "Layout"))
            }
        }

        if let routeID = profile.inputRouteProfileID {
            if let route = inputSwitchStore.routingProfile(withID: routeID) {
                let inputDevices = inputSwitchStore.connectedDevices(for: dimmingStore.displays)
                if inputDevices.isEmpty {
                    missingSections.append(L10n.string("workspace.summary.inputs", "Inputs"))
                } else {
                    inputSwitchStore.switchAll(
                        to: route,
                        devices: inputDevices
                    )
                    appliedSections += 1
                }
            } else {
                missingSections.append(L10n.string("workspace.summary.inputs", "Inputs"))
            }
        }

        if !profile.brightnessByDisplayID.isEmpty {
            for display in dimmingStore.displays {
                guard let brightness = Self.value(
                    in: profile.brightnessByDisplayID,
                    for: display
                ) else {
                    continue
                }

                dimmingStore.setBrightness(brightness, for: display.id)
            }

            appliedSections += 1
        }

        if !profile.scalingOptionIDByDisplayID.isEmpty {
            scalingStore.applyStoredOptions(
                profile.scalingOptionIDByDisplayID,
                to: dimmingStore.displays,
                refreshDisplays: refreshDisplays
            )
            appliedSections += 1
        }

        if !profile.powerStateByDisplayID.isEmpty {
            let scheduledCount = inputSwitchStore.setPowerStates(
                profile.powerStateByDisplayID,
                displays: dimmingStore.displays
            )
            if scheduledCount > 0 {
                appliedSections += 1
            } else {
                missingSections.append(L10n.string("workspace.summary.power", "Power"))
            }
        }

        if let alwaysAwakeEnabled = profile.alwaysAwakeEnabled {
            if let alwaysAwakeStore {
                alwaysAwakeStore.setEnabled(alwaysAwakeEnabled)
                appliedSections += 1
            } else {
                missingSections.append(L10n.string("workspace.summary.alwaysAwake", "Wachhalten"))
            }
        }

        if let snapshotID = profile.windowLayoutSnapshotID {
            if windowLayoutStore?.restoreSnapshot(withID: snapshotID) == true {
                appliedSections += 1
            } else {
                missingSections.append(L10n.string("workspace.summary.windows", "Fenster"))
            }
        }

        if let switcherScope = profile.windowSwitcherScope {
            if let windowSwitcherStore {
                windowSwitcherStore.setSettings(switcherScope.applying(to: windowSwitcherStore.settings))
                appliedSections += 1
            } else {
                missingSections.append(L10n.string("workspace.summary.switcher", "Fensterwechsler"))
            }
        }

        guard appliedSections > 0 else {
            lastError = missingSections.isEmpty
                ? L10n.string("workspace.apply.empty", "Dieses Profil enthält noch keine anwendbaren Aktionen.")
                : L10n.format("workspace.apply.missing", "Profil konnte nicht angewendet werden. Fehlend: %@.", missingSections.joined(separator: ", "))
            return
        }

        activeProfileID = profile.id
        selectedProfileID = profile.id
        lastMessage = missingSections.isEmpty
            ? L10n.format("workspace.applied", "%@ angewendet.", profile.name)
            : L10n.format("workspace.applied.partial", "%@ teilweise angewendet. Fehlend: %@.", profile.name, missingSections.joined(separator: ", "))
        persist()
        onProfileApplied?(profile.id)
    }

    private static func value(in values: [String: Double], for display: DimmableDisplay) -> Double? {
        values[displayKey(for: display)] ?? values["display-\(display.id)"]
    }
}
