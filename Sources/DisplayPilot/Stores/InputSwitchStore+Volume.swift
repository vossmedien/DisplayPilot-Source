import Foundation

extension InputSwitchStore {
    var isWorkingLGVolume: Bool {
        workingSourceID == Self.lgVolumeControlID
    }

    func usesWebOSVolume(for display: DimmableDisplay) -> Bool {
        isLocalNetworkControlEnabled &&
            DisplayIdentity.knownIdentity(for: display) == .lg &&
            !lgHost.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    func volumeControl(for display: DimmableDisplay, ddcControls: [DDCControlState]) -> DisplayVolumeControl {
        DisplayVolumeControl.resolve(
            usesSystemVolume: display.isBuiltIn,
            systemVolume: systemVolumeService.outputVolume(),
            usesWebOS: usesWebOSVolume(for: display),
            webOSVolume: lgVolume,
            webOSMuted: lgMuted,
            ddcControls: ddcControls
        )
    }

    func setSystemVolume(_ normalizedVolume: Double) {
        guard !isSessionSecuritySuspended else { return }
        systemVolumeService.setOutputVolume(normalizedVolume)
    }

    func refreshLGVolumeIfAvailable(for displays: [DimmableDisplay], force: Bool = false) {
        guard displays.contains(where: usesWebOSVolume(for:)) else {
            lgVolume = nil
            lgMuted = nil
            resetLGVolumeReadCache()
            return
        }

        refreshLGVolume(force: force)
    }

    func refreshLGVolume(force: Bool = false) {
        guard !isSessionSecuritySuspended,
              isLocalNetworkControlEnabled,
              !isReadingLGVolume,
              !lgHost.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        else {
            return
        }

        guard force || shouldRefreshLGVolume else {
            return
        }

        isReadingLGVolume = true
        let runtimeGeneration = captureFeatureRuntimeGeneration()
        lgVolumeReadTask = Task {
            do {
                try requireFeatureRuntimeCurrent(runtimeGeneration, requiring: [.localNetworkControl])
                let result = try await webOSService.currentVolume(
                    host: lgHost,
                    usesSecureWebSocket: lgUsesSecureWebSocket,
                    clientKey: lgClientKey
                )
                try requireFeatureRuntimeCurrent(runtimeGeneration, requiring: [.localNetworkControl])
                apply(result)
            } catch {
                if isFeatureRuntimeCurrent(runtimeGeneration) { handleInputError(error) }
            }

            guard isFeatureRuntimeCurrent(runtimeGeneration) else { return }
            isReadingLGVolume = false
        }
    }

    func setLGVolume(_ normalizedVolume: Double) {
        guard !isSessionSecuritySuspended,
              !isWorking || isWorkingLGVolume,
              requireLocalNetworkControlForAction()
        else {
            return
        }

        let clamped = min(max(normalizedVolume, 0), 1)
        lgVolumeWriteSerial &+= 1
        let requestID = lgVolumeWriteSerial
        lgVolumeWriteTask?.cancel()
        lgVolume = clamped
        lgVolumeLastReadAt = Date()
        isWorking = true
        workingSourceID = Self.lgVolumeControlID
        lastMessage = nil
        lastError = nil
        let runtimeGeneration = captureFeatureRuntimeGeneration()

        lgVolumeWriteTask = Task { @MainActor in
            do {
                try await Task.sleep(nanoseconds: SliderCommitTiming.interactiveHardwareDelayNanoseconds)
                try Task.checkCancellation()
                await rateLimiter.wait(for: "webos-volume")
                try Task.checkCancellation()
                try requireFeatureRuntimeCurrent(runtimeGeneration, requiring: [.localNetworkControl])
                let startedAt = logHardwareCommandStart("Hardware-Command webOS-volume", target: "lg")
                let result = try await webOSService.setVolume(
                    host: lgHost,
                    usesSecureWebSocket: lgUsesSecureWebSocket,
                    clientKey: lgClientKey,
                    normalizedVolume: clamped
                )
                try requireFeatureRuntimeCurrent(runtimeGeneration, requiring: [.localNetworkControl])
                guard lgVolumeWriteSerial == requestID else {
                    return
                }

                lgVolume = clamped
                apply(result)
                logHardwareCommandComplete("Hardware-Command webOS-volume", target: "lg", startedAt: startedAt)
            } catch is CancellationError {
                return
            } catch {
                guard isFeatureRuntimeCurrent(runtimeGeneration),
                      lgVolumeWriteSerial == requestID
                else {
                    return
                }

                handleInputError(error)
                logHardwareCommandFailure("Hardware-Command webOS-volume", target: "lg", error: error)
            }

            guard isFeatureRuntimeCurrent(runtimeGeneration),
                  lgVolumeWriteSerial == requestID
            else {
                return
            }

            lgVolumeWriteTask = nil
            isWorking = false
            workingSourceID = nil
        }
    }

    func setLGMuted(_ isMuted: Bool) {
        guard !isSessionSecuritySuspended,
              !isWorking,
              requireLocalNetworkControlForAction()
        else {
            return
        }

        isWorking = true
        workingSourceID = Self.lgVolumeControlID
        lastMessage = nil
        lastError = nil
        let runtimeGeneration = captureFeatureRuntimeGeneration()

        hardwareActionTask = Task {
            do {
                await rateLimiter.wait(for: "webos-mute")
                try requireFeatureRuntimeCurrent(runtimeGeneration, requiring: [.localNetworkControl])
                let startedAt = logHardwareCommandStart("Hardware-Command webOS-mute", target: "lg")
                let result = try await webOSService.setMuted(
                    host: lgHost,
                    usesSecureWebSocket: lgUsesSecureWebSocket,
                    clientKey: lgClientKey,
                    isMuted: isMuted
                )
                try requireFeatureRuntimeCurrent(runtimeGeneration, requiring: [.localNetworkControl])
                lgMuted = isMuted
                apply(result)
                logHardwareCommandComplete("Hardware-Command webOS-mute", target: "lg", startedAt: startedAt)
            } catch {
                if isFeatureRuntimeCurrent(runtimeGeneration) {
                    handleInputError(error)
                    logHardwareCommandFailure("Hardware-Command webOS-mute", target: "lg", error: error)
                }
            }

            guard isFeatureRuntimeCurrent(runtimeGeneration) else { return }
            isWorking = false
            workingSourceID = nil
        }
    }

    func apply(_ result: WebOSVolumeResult) {
        if let clientKey = result.clientKey, !clientKey.isEmpty {
            lgClientKey = clientKey
            needsLGPairingRepair = false
        }

        lgVolume = min(max(result.normalizedVolume, 0), 1)
        lgMuted = result.isMuted
        lgVolumeLastReadAt = Date()
        recordInputInfo(L10n.format(
            "hardware.volume.webOS.read",
            "LG Lautstärke gelesen: %d%%.",
            Int(((lgVolume ?? 0) * 100).rounded())
        ))
    }

    func resetLGVolumeReadCache() {
        lgVolumeLastReadAt = nil
    }

    static let lgVolumeControlID = "lg-volume"

    private var shouldRefreshLGVolume: Bool {
        guard let lgVolumeLastReadAt else {
            return true
        }

        return Date().timeIntervalSince(lgVolumeLastReadAt) >= Self.lgVolumeRefreshCacheInterval
    }

    static let lgVolumeRefreshCacheInterval: TimeInterval = 10
}
