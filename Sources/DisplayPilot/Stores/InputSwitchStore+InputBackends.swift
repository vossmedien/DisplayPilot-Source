import Foundation

extension InputSwitchStore {
    func performInputSwitch(
        _ source: DisplayInputSource,
        on device: DisplayInputDevice,
        runtimeGeneration suppliedGeneration: UInt64? = nil
    ) async throws -> InputSwitchResult {
        let runtimeGeneration = suppliedGeneration ?? captureFeatureRuntimeGeneration()
        try requireFeatureRuntimeCurrent(runtimeGeneration, requiring: [.inputProfiles])
        switch device.backend {
        case .webOS:
            let requiredFeatures: [DisplayPilotFeatureID] = [.inputProfiles, .localNetworkControl]
            try requireFeatureRuntimeCurrent(runtimeGeneration, requiring: requiredFeatures)
            if lgHost.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                let discoveryResult = try await discoveryService.discover()
                try requireFeatureRuntimeCurrent(runtimeGeneration, requiring: requiredFeatures)
                lgHost = discoveryResult.host
            }
            refreshLGMacAddressFromARP()

            await rateLimiter.wait(for: "webos-input-\(device.id)")
            try requireFeatureRuntimeCurrent(runtimeGeneration, requiring: requiredFeatures)
            let startedAt = logHardwareCommandStart("Hardware-Command webOS-input", target: device.id)
            do {
                let result = try await webOSService.switchInput(
                    host: lgHost,
                    usesSecureWebSocket: lgUsesSecureWebSocket,
                    clientKey: lgClientKey,
                    inputID: source.value
                )
                try requireFeatureRuntimeCurrent(runtimeGeneration, requiring: requiredFeatures)
                logHardwareCommandComplete("Hardware-Command webOS-input", target: device.id, startedAt: startedAt)
                return result
            } catch {
                logHardwareCommandFailure("Hardware-Command webOS-input", target: device.id, error: error)
                throw error
            }
        case .ddcCI:
            await rateLimiter.wait(for: "ddc-input-\(device.id)")
            try requireFeatureRuntimeCurrent(runtimeGeneration, requiring: [.inputProfiles])
            let startedAt = logHardwareCommandStart("DDC-Command input-switch", target: device.id)
            do {
                let result = try await performDDCInputSwitch(
                    source,
                    on: device,
                    runtimeGeneration: runtimeGeneration
                )
                try requireFeatureRuntimeCurrent(runtimeGeneration, requiring: [.inputProfiles])
                logHardwareCommandComplete("DDC-Command input-switch", target: device.id, startedAt: startedAt)
                return result
            } catch {
                logHardwareCommandFailure("DDC-Command input-switch", target: device.id, error: error)
                throw error
            }
        }
    }

    func readCurrentSource(
        on device: DisplayInputDevice,
        runtimeGeneration suppliedGeneration: UInt64? = nil
    ) async throws -> DisplayInputSource? {
        let runtimeGeneration = suppliedGeneration ?? captureFeatureRuntimeGeneration()
        try requireFeatureRuntimeCurrent(runtimeGeneration, requiring: [.inputProfiles])
        switch device.backend {
        case .webOS:
            let requiredFeatures: [DisplayPilotFeatureID] = [.inputProfiles, .localNetworkControl]
            try requireFeatureRuntimeCurrent(runtimeGeneration, requiring: requiredFeatures)
            if lgHost.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                let discoveryResult = try await discoveryService.discover()
                try requireFeatureRuntimeCurrent(runtimeGeneration, requiring: requiredFeatures)
                lgHost = discoveryResult.host
            }

            await rateLimiter.wait(for: "webos-current-input-\(device.id)")
            try requireFeatureRuntimeCurrent(runtimeGeneration, requiring: requiredFeatures)
            let startedAt = logHardwareCommandStart("Hardware-Command webOS-current-input", target: device.id)
            let result: CurrentInputResult
            do {
                result = try await webOSService.currentInput(
                    host: lgHost,
                    usesSecureWebSocket: lgUsesSecureWebSocket,
                    clientKey: lgClientKey
                )
                try requireFeatureRuntimeCurrent(runtimeGeneration, requiring: requiredFeatures)
                logHardwareCommandComplete("Hardware-Command webOS-current-input", target: device.id, startedAt: startedAt)
            } catch {
                logHardwareCommandFailure("Hardware-Command webOS-current-input", target: device.id, error: error)
                throw error
            }

            if let clientKey = result.clientKey, !clientKey.isEmpty {
                lgClientKey = clientKey
            }

            guard let inputID = result.inputID else {
                return nil
            }

            return device.source(withRawValue: inputID)
        case .ddcCI:
            await rateLimiter.wait(for: "ddc-current-input-\(device.id)")
            try requireFeatureRuntimeCurrent(runtimeGeneration, requiring: [.inputProfiles])
            let startedAt = logHardwareCommandStart("DDC-Command current-input", target: device.id)
            let value: UInt16
            do {
                value = try await readDDCCurrentInput(
                    on: device,
                    runtimeGeneration: runtimeGeneration
                )
                try requireFeatureRuntimeCurrent(runtimeGeneration, requiring: [.inputProfiles])
                logHardwareCommandComplete("DDC-Command current-input", target: device.id, startedAt: startedAt)
            } catch {
                logHardwareCommandFailure("DDC-Command current-input", target: device.id, error: error)
                throw error
            }
            let hexValue = String(format: "0x%02X", value)
            return device.source(withRawValue: hexValue)
        }
    }
}
