import Foundation

extension InputSwitchStore {
    func repairLGPairing() {
        guard !isSessionSecuritySuspended,
              requireLocalNetworkControlForAction()
        else { return }
        needsLGPairingRepair = false
        lgClientKey = ""
        requestLGPairing()
    }

    func refreshLGTrustState() {
        lgTrustState = (webOSService as? any WebOSTrustManaging)?.trustState(for: lgHost) ?? .unavailable
    }

    func resetLGTrustBinding() {
        guard !isSessionSecuritySuspended else { return }
        guard let trustManager = webOSService as? any WebOSTrustManaging else {
            lastError = InputSwitchError.webOSTrustUnavailable.localizedDescription
            return
        }
        do {
            try trustManager.resetTrust(for: lgHost)
            needsLGTrustRepair = false
            refreshLGTrustState()
            lastMessage = L10n.string("input.lg.trustReset", "LG-Zertifikatsbindung zurückgesetzt.")
            lastError = nil
            recordInputInfo()
        } catch {
            lastError = error.localizedDescription
            recordInputError()
        }
    }

    func repairLGTrust() {
        guard requireLocalNetworkControlForAction() else { return }
        resetLGTrustBinding()
        guard lastError == nil else {
            return
        }
        requestLGPairing()
    }

    func discoverLGHost() {
        guard !isSessionSecuritySuspended,
              !isDiscoveringLG,
              requireLocalNetworkControlForAction()
        else {
            return
        }

        isDiscoveringLG = true
        lastMessage = nil
        lastError = nil
        let runtimeGeneration = captureFeatureRuntimeGeneration()

        discoveryTask = Task {
            do {
                try requireFeatureRuntimeCurrent(runtimeGeneration, requiring: [.localNetworkControl])
                let result = try await discoveryService.discover()
                try requireFeatureRuntimeCurrent(runtimeGeneration, requiring: [.localNetworkControl])
                lgHost = result.host
                refreshLGMacAddressFromARP()
                if let name = result.name, !name.isEmpty {
                    lastMessage = L10n.format("input.lg.foundWithName", "LG gefunden: %@ (%@)", result.host, name)
                } else {
                    lastMessage = L10n.format("input.lg.found", "LG gefunden: %@", result.host)
                }
                recordInputInfo()
            } catch {
                if isFeatureRuntimeCurrent(runtimeGeneration) {
                    lastError = error.localizedDescription
                    recordInputError()
                }
            }

            guard isFeatureRuntimeCurrent(runtimeGeneration) else { return }
            isDiscoveringLG = false
        }
    }

    func requestLGPairing() {
        guard !isSessionSecuritySuspended,
              !isWorking,
              requireLocalNetworkControlForAction()
        else {
            return
        }

        isWorking = true
        workingSourceID = "lg-pairing"
        lastMessage = nil
        lastError = nil
        let runtimeGeneration = captureFeatureRuntimeGeneration()

        hardwareActionTask = Task {
            do {
                try requireFeatureRuntimeCurrent(runtimeGeneration, requiring: [.localNetworkControl])
                refreshLGMacAddressFromARP()
                try requireFeatureRuntimeCurrent(runtimeGeneration, requiring: [.localNetworkControl])
                let result = try await webOSService.requestPairing(
                    host: lgHost,
                    usesSecureWebSocket: lgUsesSecureWebSocket,
                    clientKey: lgClientKey
                )
                try requireFeatureRuntimeCurrent(runtimeGeneration, requiring: [.localNetworkControl])
                apply(result)
                needsLGPairingRepair = false
                needsLGTrustRepair = false
                refreshLGTrustState()
            } catch {
                if isFeatureRuntimeCurrent(runtimeGeneration) { handleInputError(error) }
            }

            guard isFeatureRuntimeCurrent(runtimeGeneration) else { return }
            isWorking = false
            workingSourceID = nil
        }
    }
}
