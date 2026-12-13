import CoreGraphics
import Foundation

extension InputSwitchStore {
    func performLGPower(
        isOn: Bool,
        runtimeGeneration suppliedGeneration: UInt64? = nil
    ) async throws -> DisplayPowerResult {
        let runtimeGeneration = suppliedGeneration ?? captureFeatureRuntimeGeneration()
        let requiredFeatures: [DisplayPilotFeatureID] = [.displayPower, .localNetworkControl]
        try requireFeatureRuntimeCurrent(runtimeGeneration, requiring: requiredFeatures)
        if lgHost.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, !isOn {
            let discoveryResult = try await discoveryService.discover()
            try requireFeatureRuntimeCurrent(runtimeGeneration, requiring: requiredFeatures)
            lgHost = discoveryResult.host
        }

        refreshLGMacAddressFromARP()

        if isOn {
            let macAddress = lgMACAddress.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !macAddress.isEmpty else {
                throw InputSwitchError.invalidWakeOnLANAddress
            }

            await rateLimiter.wait(for: "wol-lg-power")
            try requireFeatureRuntimeCurrent(runtimeGeneration, requiring: requiredFeatures)
            let startedAt = logHardwareCommandStart("Hardware-Command wake-on-lan", target: "lg")
            do {
                let result = try wakeOnLANService.wake(
                    macAddress: macAddress,
                    host: lgHost.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                        ? nil
                        : lgHost.trimmingCharacters(in: .whitespacesAndNewlines)
                )
                try requireFeatureRuntimeCurrent(runtimeGeneration, requiring: requiredFeatures)
                logHardwareCommandComplete("Hardware-Command wake-on-lan", target: "lg", startedAt: startedAt)
                return result
            } catch {
                logHardwareCommandFailure("Hardware-Command wake-on-lan", target: "lg", error: error)
                throw error
            }
        }

        await rateLimiter.wait(for: "webos-lg-power")
        try requireFeatureRuntimeCurrent(runtimeGeneration, requiring: requiredFeatures)
        let startedAt = logHardwareCommandStart("Hardware-Command webOS-power", target: "lg")
        do {
            let result = try await webOSService.turnOff(
                host: lgHost,
                usesSecureWebSocket: lgUsesSecureWebSocket,
                clientKey: lgClientKey
            )
            try requireFeatureRuntimeCurrent(runtimeGeneration, requiring: requiredFeatures)
            logHardwareCommandComplete("Hardware-Command webOS-power", target: "lg", startedAt: startedAt)
            return result
        } catch {
            logHardwareCommandFailure("Hardware-Command webOS-power", target: "lg", error: error)
            throw error
        }
    }

    func refreshLGMacAddressFromARP() {
        guard isLocalNetworkControlEnabled else { return }
        let current = lgMACAddress.trimmingCharacters(in: .whitespacesAndNewlines)
        guard current.isEmpty,
              let macAddress = wakeOnLANService.arpMACAddress(for: lgHost)
        else {
            return
        }

        lgMACAddress = macAddress
    }

    func performDDCPower(
        displayID: CGDirectDisplayID,
        displayName: String,
        isOn: Bool,
        strategy: DDCPhysicalPowerStrategy,
        runtimeGeneration suppliedGeneration: UInt64? = nil
    ) async throws -> DisplayPowerResult {
        let runtimeGeneration = suppliedGeneration ?? captureFeatureRuntimeGeneration()
        try requireFeatureRuntimeCurrent(runtimeGeneration, requiring: [.displayPower])
        await rateLimiter.wait(for: "ddc-power-\(displayID)")
        try requireFeatureRuntimeCurrent(runtimeGeneration, requiring: [.displayPower])
        let target = "display-\(displayID)"
        let startedAt = logHardwareCommandStart("DDC-Command power-\(isOn ? "on" : "off")", target: target)
        do {
            let result = try await ddcService.setPower(
                displayID: displayID,
                displayName: displayName,
                isOn: isOn,
                strategy: strategy
            )
            try requireFeatureRuntimeCurrent(runtimeGeneration, requiring: [.displayPower])
            logHardwareCommandComplete("DDC-Command power-\(isOn ? "on" : "off")", target: target, startedAt: startedAt)
            return result
        } catch {
            logHardwareCommandFailure("DDC-Command power-\(isOn ? "on" : "off")", target: target, error: error)
            throw error
        }
    }

    func performDDCPower(
        identity: DisplayIdentity,
        isOn: Bool,
        strategy: DDCPhysicalPowerStrategy,
        runtimeGeneration suppliedGeneration: UInt64? = nil
    ) async throws -> DisplayPowerResult {
        let runtimeGeneration = suppliedGeneration ?? captureFeatureRuntimeGeneration()
        try requireFeatureRuntimeCurrent(runtimeGeneration, requiring: [.displayPower])
        await rateLimiter.wait(for: "ddc-power-\(identity.id)")
        try requireFeatureRuntimeCurrent(runtimeGeneration, requiring: [.displayPower])
        let startedAt = logHardwareCommandStart("DDC-Command power-\(isOn ? "on" : "off")", target: identity.id)
        do {
            let result = try await ddcService.setPower(display: identity, isOn: isOn, strategy: strategy)
            try requireFeatureRuntimeCurrent(runtimeGeneration, requiring: [.displayPower])
            logHardwareCommandComplete("DDC-Command power-\(isOn ? "on" : "off")", target: identity.id, startedAt: startedAt)
            return result
        } catch {
            logHardwareCommandFailure("DDC-Command power-\(isOn ? "on" : "off")", target: identity.id, error: error)
            throw error
        }
    }
}
