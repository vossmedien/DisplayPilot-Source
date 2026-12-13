import Foundation

extension InputSwitchStore {
    func probeDDCBridge(displays: [DimmableDisplay]? = nil) {
        guard !isSessionSecuritySuspended,
              isCoreFeatureEnabled(.displayControl),
              isInputProfilesEnabled
        else { return }
        ddcProbeTask = Task {
            await probeDDCBridgeAsync(displays: displays)
        }
    }

    @discardableResult
    func probeDDCBridgeAsync(displays: [DimmableDisplay]? = nil) async -> [DDCBridgeDiagnostic] {
        let runtimeGeneration = captureFeatureRuntimeGeneration()
        do {
            try requireFeatureRuntimeCurrent(
                runtimeGeneration,
                requiring: [.displayControl, .inputProfiles]
            )
        } catch { return [] }
        guard !isProbingDDC else { return ddcDiagnostics }

        let externalDisplays = displays?.filter { !$0.isBuiltIn } ?? []
        if displays != nil, externalDisplays.isEmpty {
            ddcDiagnostics = []
            ddcLastMessage = L10n.string(
                "hardware.ddc.noExternalDisplays",
                "Keine externen DDC/CI-Displays angeschlossen."
            )
            ddcLastError = nil
            recordDDCInfo()
            return []
        }

        isProbingDDC = true
        ddcLastMessage = nil
        ddcLastError = nil
        defer {
            if isFeatureRuntimeCurrent(runtimeGeneration) {
                isProbingDDC = false
            }
        }

        await rateLimiter.wait(for: "ddc-probe-bridge")
        do {
            try requireFeatureRuntimeCurrent(
                runtimeGeneration,
                requiring: [.displayControl, .inputProfiles]
            )
        } catch { return [] }
        let target = displays == nil ? "managed-displays" : "connected-displays"
        let startedAt = logHardwareCommandStart("DDC-Command probe-bridge", target: target)
        let diagnostics: [DDCBridgeDiagnostic]
        if displays == nil {
            diagnostics = await ddcService.probe(displays: [.lg, .ultrawide])
        } else {
            diagnostics = await ddcService.probe(displays: externalDisplays)
        }
        do {
            try requireFeatureRuntimeCurrent(
                runtimeGeneration,
                requiring: [.displayControl, .inputProfiles]
            )
        } catch { return [] }
        logHardwareCommandComplete("DDC-Command probe-bridge", target: target, startedAt: startedAt)
        ddcDiagnostics = diagnostics

        let readyCount = diagnostics.filter(\.isAvailable).count
        if readyCount > 0 {
            ddcLastMessage = L10n.format(
                readyCount == 1 ? "ddc.ready.one" : "ddc.ready.many",
                readyCount == 1 ? "DDC Bridge bereit für %d Display." : "DDC Bridge bereit für %d Displays.",
                readyCount
            )
            recordDDCInfo()
        } else {
            ddcLastError = L10n.string(
                "ddc.noBus",
                "Kein klassischer DDC/I2C-Bus gefunden. Der native Bridge-Code ist aktiv; für diese Hardware fehlt wahrscheinlich noch der Apple-DCP/IOAV-Pfad."
            )
            recordDDCError()
        }

        return diagnostics
    }


    func performDDCInputSwitch(
        _ source: DisplayInputSource,
        on device: DisplayInputDevice,
        runtimeGeneration suppliedGeneration: UInt64? = nil
    ) async throws -> InputSwitchResult {
        let runtimeGeneration = suppliedGeneration ?? captureFeatureRuntimeGeneration()
        try requireFeatureRuntimeCurrent(runtimeGeneration, requiring: [.inputProfiles])
        guard let sourceValue = UInt16(source.value.replacingOccurrences(of: "0x", with: ""), radix: 16) else {
            throw InputSwitchError.invalidDDCInputValue(source.value)
        }

        if let runtimeDisplayID = device.runtimeDisplayID {
            _ = try await ddcService.setVCPFeature(
                displayID: runtimeDisplayID,
                displayName: device.display.name,
                feature: .inputSource,
                value: sourceValue
            )
            try requireFeatureRuntimeCurrent(runtimeGeneration, requiring: [.inputProfiles])
            return InputSwitchResult(
                message: L10n.format("input.ddc.sent", "%@ Input %@ gesendet.", device.display.name, source.title),
                clientKey: nil
            )
        }

        let result = try await ddcService.switchInput(display: device.display, source: source)
        try requireFeatureRuntimeCurrent(runtimeGeneration, requiring: [.inputProfiles])
        return result
    }

    func readDDCCurrentInput(
        on device: DisplayInputDevice,
        runtimeGeneration suppliedGeneration: UInt64? = nil
    ) async throws -> UInt16 {
        let runtimeGeneration = suppliedGeneration ?? captureFeatureRuntimeGeneration()
        try requireFeatureRuntimeCurrent(runtimeGeneration, requiring: [.inputProfiles])
        if let runtimeDisplayID = device.runtimeDisplayID {
            let value = try await ddcService.readVCPFeature(
                displayID: runtimeDisplayID,
                displayName: device.display.name,
                feature: .inputSource
            )
            try requireFeatureRuntimeCurrent(runtimeGeneration, requiring: [.inputProfiles])
            return value.currentValue
        }

        let value = try await ddcService.currentInput(display: device.display)
        try requireFeatureRuntimeCurrent(runtimeGeneration, requiring: [.inputProfiles])
        return value
    }
}
