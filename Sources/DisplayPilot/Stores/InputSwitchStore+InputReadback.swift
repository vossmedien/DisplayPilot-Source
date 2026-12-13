import Foundation

extension InputSwitchStore {
    func readCurrentInputs(savesTo profile: InputRoutingProfile?, devices targetDevices: [DisplayInputDevice]?) {
        guard !isSessionSecuritySuspended, !isReadingInputs, !isWorking else {
            return
        }

        let readableDevices = targetDevices ?? devices
        guard !readableDevices.isEmpty else {
            lastMessage = nil
            lastError = L10n.string(
                "input.profile.noConnectedDisplays.detail",
                "Es ist aktuell kein angeschlossener Monitor mit Input-Steuerung verfügbar."
            )
            recordInputError()
            return
        }

        isReadingInputs = true
        lastMessage = nil
        lastError = nil
        let runtimeGeneration = captureFeatureRuntimeGeneration()

        inputReadTask = Task {
            var nextCurrentSourceIDByDeviceID = currentSourceIDByDeviceID
            var learnedCount = 0
            var skippedDisplayNames: [String] = []

            for device in readableDevices {
                guard isFeatureRuntimeCurrent(runtimeGeneration) else { break }
                do {
                    if let source = try await readCurrentSource(
                        on: device,
                        runtimeGeneration: runtimeGeneration
                    ) {
                        try requireFeatureRuntimeCurrent(runtimeGeneration, requiring: [.inputProfiles])
                        nextCurrentSourceIDByDeviceID[device.id] = source.id
                        if let profile {
                            setSourceID(source.id, for: profile, device: device)
                        }
                        learnedCount += 1
                    } else {
                        skippedDisplayNames.append(device.display.name)
                    }
                } catch InputSwitchError.webOSPermissionDenied where isFeatureRuntimeCurrent(runtimeGeneration) {
                    needsLGPairingRepair = true
                    skippedDisplayNames.append(device.display.name)
                } catch {
                    if isFeatureRuntimeCurrent(runtimeGeneration) {
                        flagLGPermissionRepairIfNeeded(error)
                        skippedDisplayNames.append(device.display.name)
                    }
                }
            }

            guard isFeatureRuntimeCurrent(runtimeGeneration) else { return }

            currentSourceIDByDeviceID = nextCurrentSourceIDByDeviceID
            finishCurrentInputRead(learnedCount: learnedCount, skippedDisplayNames: skippedDisplayNames, profile: profile)
            isReadingInputs = false
        }
    }

    private func finishCurrentInputRead(
        learnedCount: Int,
        skippedDisplayNames: [String],
        profile: InputRoutingProfile?
    ) {
        if learnedCount == 0 {
            if needsLGPairingRepair {
                lastError = L10n.string(
                    "input.lg.permissionRepair",
                    "LG webOS hat die Berechtigung verweigert. Starte das Pairing neu und bestätige die Anfrage am TV."
                )
            } else {
                lastError = L10n.string(
                    "input.profile.learn.none",
                    "Aktuelle Inputs konnten nicht automatisch gelesen werden. Trage die Zuordnung in den Einstellungen ein."
                )
            }
        } else if skippedDisplayNames.isEmpty {
            if let profile {
                lastMessage = L10n.format(
                    "input.profile.learnedForProfile",
                    "%d Inputs für %@ gemerkt.",
                    learnedCount,
                    profileTitle(for: profile)
                )
            } else {
                lastMessage = L10n.format(
                    "input.current.read",
                    "%d aktuelle Inputs gelesen.",
                    learnedCount
                )
            }
        } else {
            lastMessage = L10n.format(
                "input.profile.learned.partial",
                "%d Inputs gemerkt. Nicht automatisch lesbar: %@.",
                learnedCount,
                skippedDisplayNames.joined(separator: ", ")
            )
        }

        recordInputInfo()
        recordInputError()
    }
}
