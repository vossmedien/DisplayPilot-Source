import Foundation

extension DisplayHardwareStore {
    func probeDDCControls(
        displays: [DimmableDisplay],
        scalingStore: DisplayScalingStore,
        inputSwitchStore: InputSwitchStore
    ) {
        guard !isSessionSecuritySuspended, hasDisplayControlAccess else { return }
        ddcProbeTask?.cancel()
        let taskSecurityGeneration = sessionSecurityGeneration
        ddcProbeTask = Task { @MainActor [weak self] in
            guard let self else { return }
            await probeDDCControlsAsync(
                displays: displays,
                scalingStore: scalingStore,
                inputSwitchStore: inputSwitchStore
            )
            if taskSecurityGeneration == sessionSecurityGeneration {
                ddcProbeTask = nil
            }
        }
    }

    @discardableResult
    func probeDDCControlsAsync(
        displays: [DimmableDisplay],
        scalingStore: DisplayScalingStore,
        inputSwitchStore: InputSwitchStore
    ) async -> [String: [DDCControlState]] {
        guard !isSessionSecuritySuspended,
              hasDisplayControlAccess,
              !isProbingDDCControls
        else {
            return ddcControlStatesByDisplayID
        }
        let securityGeneration = sessionSecurityGeneration

        let probeDisplays = displays.filter { !$0.isBuiltIn }
        guard !probeDisplays.isEmpty else {
            lastMessage = L10n.string(
                "hardware.ddc.noExternalDisplays",
                "Keine externen DDC/CI-Displays angeschlossen."
            )
            lastError = nil
            DiagnosticsEventStore.shared.recordInfo(source: "Hardware", message: lastMessage)
            refresh(
                displays: displays,
                scalingStore: scalingStore,
                inputSwitchStore: inputSwitchStore,
                force: true
            )
            return [:]
        }

        isProbingDDCControls = true
        lastMessage = nil
        lastError = nil
        defer {
            if securityGeneration == sessionSecurityGeneration {
                isProbingDDCControls = false
            }
        }

        let features: [DDCVCPFeature] = [.brightness, .contrast, .audioVolume, .inputSource, .powerMode]
        await rateLimiter.wait(for: "ddc-probe-controls")
        guard !Task.isCancelled,
              !isSessionSecuritySuspended,
              hasDisplayControlAccess,
              securityGeneration == sessionSecurityGeneration
        else { return ddcControlStatesByDisplayID }
        let startedAt = DisplayPerformanceTimer.now()
        DisplayPilotLog.performance.info("DDC-Command probe-controls start displays \(probeDisplays.count, privacy: .public)")
        let states = await ddcService.probeControls(displays: probeDisplays, features: features)
        guard !Task.isCancelled,
              !isSessionSecuritySuspended,
              hasDisplayControlAccess,
              securityGeneration == sessionSecurityGeneration
        else { return ddcControlStatesByDisplayID }
        let elapsed = DisplayPerformanceTimer.formattedElapsedMilliseconds(since: startedAt)
        DisplayPilotLog.performance.info("DDC-Command probe-controls completed displays \(probeDisplays.count, privacy: .public) in \(elapsed, privacy: .public) ms")
        ddcControlStatesByDisplayID = states
        refresh(
            displays: displays,
            scalingStore: scalingStore,
            inputSwitchStore: inputSwitchStore
        )

        let supportedCount = states.values.flatMap(\.self).filter(\.isWritable).count
        if supportedCount > 0 {
            lastMessage = L10n.format("hardware.ddc.probed", "%d DDC/CI-Controls verfügbar.", supportedCount)
            DiagnosticsEventStore.shared.recordInfo(source: "Hardware", message: lastMessage)
        } else {
            lastError = L10n.string(
                "hardware.ddc.none",
                "Keine stabil lesbaren DDC/CI-Controls gefunden. Nicht unterstützte Controls bleiben deaktiviert."
            )
            DiagnosticsEventStore.shared.recordError(source: "Hardware", message: lastError)
        }

        return states
    }
}
