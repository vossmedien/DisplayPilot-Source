import Foundation

extension InputSwitchStore {
    func switchInput(_ source: DisplayInputSource, on device: DisplayInputDevice) {
        guard !isSessionSecuritySuspended, !isWorking else {
            return
        }

        isWorking = true
        workingSourceID = source.id
        lastMessage = nil
        lastError = nil
        let runtimeGeneration = captureFeatureRuntimeGeneration()

        hardwareActionTask = Task {
            do {
                let result = try await performInputSwitch(
                    source,
                    on: device,
                    runtimeGeneration: runtimeGeneration
                )
                try requireFeatureRuntimeCurrent(runtimeGeneration, requiring: [.inputProfiles])
                apply(result)
                currentSourceIDByDeviceID[device.id] = source.id
            } catch {
                if isFeatureRuntimeCurrent(runtimeGeneration) { handleInputError(error) }
            }

            guard isFeatureRuntimeCurrent(runtimeGeneration) else { return }
            isWorking = false
            workingSourceID = nil
        }
    }

    func switchAllToLocalDevice() {
        switchAll(to: primaryRoutingProfile)
    }

    func switchAll(to profile: InputRoutingProfile, devices targetDevices: [DisplayInputDevice]? = nil) {
        guard !isSessionSecuritySuspended, !isWorking else {
            return
        }

        let switchDevices = targetDevices ?? devices
        guard !switchDevices.isEmpty else {
            lastMessage = nil
            lastError = L10n.string(
                "input.profile.noConnectedDisplays.detail",
                "Es ist aktuell kein angeschlossener Monitor mit Input-Steuerung verfügbar."
            )
            recordInputError()
            return
        }

        isWorking = true
        workingSourceID = workingID(for: profile)
        lastMessage = nil
        lastError = nil
        let runtimeGeneration = captureFeatureRuntimeGeneration()

        hardwareActionTask = Task {
            var switchedCount = 0
            var failures: [String] = []

            for device in switchDevices {
                guard isFeatureRuntimeCurrent(runtimeGeneration) else { break }
                guard let source = source(for: profile, device: device) else {
                    continue
                }

                do {
                    let result = try await performInputSwitch(
                        source,
                        on: device,
                        runtimeGeneration: runtimeGeneration
                    )
                    try requireFeatureRuntimeCurrent(runtimeGeneration, requiring: [.inputProfiles])
                    apply(result)
                    currentSourceIDByDeviceID[device.id] = source.id
                    switchedCount += 1
                } catch {
                    if isFeatureRuntimeCurrent(runtimeGeneration) {
                        flagLGPermissionRepairIfNeeded(error)
                        failures.append("\(device.display.name): \(error.localizedDescription)")
                    }
                }
            }

            guard isFeatureRuntimeCurrent(runtimeGeneration) else { return }

            if switchedCount > 0 {
                activeRoutingProfileID = profile.id
                lastMessage = L10n.format(
                    "input.profile.switch.sent",
                    "%d Monitore auf %@ geschaltet.",
                    switchedCount,
                    profile.title(localDeviceName: localDeviceName)
                )
                if !failures.isEmpty {
                    lastError = L10n.format(
                        "input.profile.switch.partial",
                        "%d Monitore geschaltet, Fehler: %@",
                        switchedCount,
                        failures.joined(separator: " · ")
                    )
                }
            } else if let firstFailure = failures.first {
                lastError = needsLGPairingRepair
                    ? L10n.string(
                        "input.lg.permissionRepair",
                        "LG webOS hat die Berechtigung verweigert. Starte das Pairing neu und bestätige die Anfrage am TV."
                    )
                    : firstFailure
            } else {
                lastError = L10n.string(
                    "input.profile.switch.none",
                    "Für dieses Geräteprofil ist kein schaltbarer Monitor-Input hinterlegt."
                )
            }

            recordInputInfo()
            recordInputError()

            isWorking = false
            workingSourceID = nil
        }
    }


    func refreshCurrentInputs(devices targetDevices: [DisplayInputDevice]? = nil) {
        readCurrentInputs(savesTo: nil, devices: targetDevices)
    }

    func rememberCurrentInputsForLocalDevice(devices targetDevices: [DisplayInputDevice]? = nil) {
        rememberCurrentInputs(for: primaryRoutingProfile, devices: targetDevices)
    }

    func rememberCurrentInputs(for profile: InputRoutingProfile, devices targetDevices: [DisplayInputDevice]? = nil) {
        readCurrentInputs(savesTo: profile, devices: targetDevices)
    }
}
