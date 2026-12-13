import Foundation

extension InputSwitchStore {
    func localSourceID(for device: DisplayInputDevice) -> String {
        sourceID(for: primaryRoutingProfile, device: device)
    }

    func sourceID(for profile: InputRoutingProfile, device: DisplayInputDevice) -> String {
        let persistedProfile = routingProfile(withID: profile.id) ?? profile
        if let sourceID = persistedProfile.sourceIDByDeviceID[device.id],
           device.source(withID: sourceID) != nil {
            return sourceID
        }

        return persistedProfile.defaultSourceID(for: device)
    }

    func localSource(for device: DisplayInputDevice) -> DisplayInputSource? {
        source(for: primaryRoutingProfile, device: device)
    }

    func source(for profile: InputRoutingProfile, device: DisplayInputDevice) -> DisplayInputSource? {
        device.source(withID: sourceID(for: profile, device: device))
    }

    func setLocalSourceID(_ sourceID: String, for device: DisplayInputDevice) {
        setSourceID(sourceID, for: primaryRoutingProfile, device: device)
    }

    func setSourceID(_ sourceID: String, for profile: InputRoutingProfile, device: DisplayInputDevice) {
        guard device.source(withID: sourceID) != nil else {
            return
        }

        guard let index = routingProfiles.firstIndex(where: { $0.id == profile.id }) else {
            return
        }

        routingProfiles[index].sourceIDByDeviceID[device.id] = sourceID
        saveRoutingProfiles()
    }

    func hasInferredSourceIDs(for targetDevices: [DisplayInputDevice]) -> Bool {
        routingProfiles.contains { profile in
            targetDevices.contains { device in
                guard let persistedSourceID = profile.sourceIDByDeviceID[device.id] else {
                    return true
                }

                return device.source(withID: persistedSourceID) == nil
            }
        }
    }

    func persistDefaultSourceIDs(for targetDevices: [DisplayInputDevice]) {
        guard !targetDevices.isEmpty else {
            lastMessage = nil
            lastError = L10n.string(
                "input.profile.noConnectedDisplays.detail",
                "Es ist aktuell kein angeschlossener Monitor mit Input-Steuerung verfügbar."
            )
            return
        }

        var updatedCount = 0
        for profileIndex in routingProfiles.indices {
            for device in targetDevices {
                let currentSourceID = routingProfiles[profileIndex].sourceIDByDeviceID[device.id]
                guard currentSourceID.flatMap(device.source(withID:)) == nil else {
                    continue
                }

                let defaultSourceID = routingProfiles[profileIndex].defaultSourceID(for: device)
                guard device.source(withID: defaultSourceID) != nil else {
                    continue
                }

                routingProfiles[profileIndex].sourceIDByDeviceID[device.id] = defaultSourceID
                updatedCount += 1
            }
        }

        if updatedCount > 0 {
            saveRoutingProfiles()
        }

        lastError = nil
        lastMessage = L10n.format(
            "input.profile.defaults.saved",
            "%d Standard-Zuordnungen für angeschlossene Monitore gespeichert.",
            updatedCount
        )
    }

    func localProfileSummary(displayName: (DisplayIdentity) -> String) -> String {
        profileSummary(primaryRoutingProfile, displayName: displayName)
    }

    func connectedDevices(for displays: [DimmableDisplay]) -> [DisplayInputDevice] {
        displays
            .filter { !$0.isBuiltIn }
            .map { display in
                if DisplayIdentity.knownIdentity(for: display) == .lg {
                    return DisplayInputDevice.lgWebOS.connected(to: display)
                }

                return DisplayInputDevice.ddcDevice(for: display)
            }
    }

    func profileSummary(
        _ profile: InputRoutingProfile,
        devices targetDevices: [DisplayInputDevice]? = nil,
        displayName: (DisplayIdentity) -> String
    ) -> String {
        let summaryDevices = targetDevices ?? devices
        let summary = summaryDevices.compactMap { device in
            guard let source = source(for: profile, device: device) else {
                return nil
            }

            return "\(displayName(device.display)): \(source.title)"
        }
        .joined(separator: " · ")

        if summary.isEmpty {
            return L10n.string(
                "input.profile.noConnectedDisplays",
                "Keine angeschlossenen inputfähigen Monitore"
            )
        }

        return summary
    }

    func routePlan(
        for profile: InputRoutingProfile,
        devices targetDevices: [DisplayInputDevice]
    ) -> InputRoutePlan {
        guard !targetDevices.isEmpty else {
            return InputRoutePlan(
                profileID: profile.id,
                profileTitle: profileTitle(for: profile),
                state: .unavailable,
                steps: []
            )
        }

        let steps = targetDevices.map { device in
            let persistedProfile = routingProfile(withID: profile.id) ?? profile
            let storedSourceID = persistedProfile.sourceIDByDeviceID[device.id]
            let source = storedSourceID.flatMap(device.source(withID:)) ??
                (storedSourceID == nil ? device.source(withID: persistedProfile.defaultSourceID(for: device)) : nil)
            return InputRouteStep(
                deviceID: device.id,
                displayName: device.display.name,
                backendTitle: device.backend.title,
                sourceID: source?.id,
                sourceTitle: source?.title,
                state: source == nil ? .incomplete : .ready
            )
        }

        let state: InputRoutePlanState = steps.allSatisfy { $0.state == .ready }
            ? .ready
            : .incomplete

        return InputRoutePlan(
            profileID: profile.id,
            profileTitle: profileTitle(for: profile),
            state: state,
            steps: steps
        )
    }

    func routePlans(devices targetDevices: [DisplayInputDevice]) -> [InputRoutePlan] {
        routingProfiles.map { routePlan(for: $0, devices: targetDevices) }
    }

    func profileTitle(for profile: InputRoutingProfile) -> String {
        (routingProfile(withID: profile.id) ?? profile).title(localDeviceName: localDeviceName)
    }

    func profileSymbolName(for profile: InputRoutingProfile) -> String {
        (routingProfile(withID: profile.id) ?? profile).symbolName
    }

    var usesIdenticalRoutingProfiles: Bool {
        usesIdenticalRoutingProfiles(for: devices)
    }

    func usesIdenticalRoutingProfiles(for targetDevices: [DisplayInputDevice]) -> Bool {
        guard routingProfiles.count >= 2 else {
            return false
        }

        let firstProfile = routingProfiles[0]
        let secondProfile = routingProfiles[1]
        return targetDevices.allSatisfy { device in
            sourceID(for: firstProfile, device: device) == sourceID(for: secondProfile, device: device)
        }
    }

    func workingID(for profile: InputRoutingProfile) -> String {
        "input-profile-\(profile.id)"
    }

    func routingProfile(withID id: String) -> InputRoutingProfile? {
        routingProfiles.first { $0.id == id }
    }

    func saveRoutingProfiles() {
        settingsStore.updateInputSettings { $0.routingProfiles = routingProfiles }
    }

    func normalizedProfileName(_ name: String) -> String {
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmedName.isEmpty
            ? L10n.string("input.profile.unnamed", "Unbenannt")
            : trimmedName
    }
}
