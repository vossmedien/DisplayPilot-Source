import Foundation

extension DisplayHardwareStore {
    @discardableResult
    func setNativeBrightnessAwaitingWrite(
        _ normalizedValue: Double,
        for display: DimmableDisplay
    ) async -> Bool {
        guard hasDisplayControlAccess else { return false }
        let displayKey = Self.displayKey(for: display)
        let controlID = Self.nativeBrightnessControlID(display: display)
        let requestedValue = min(max(normalizedValue, 0), 1)
        setNativeBrightness(requestedValue, for: display)

        guard let requestID = nativeBrightnessRequestIDByDisplayID[displayKey],
              let writeTask = nativeBrightnessWriteTasksByDisplayID[displayKey]
        else { return false }
        await writeTask.value
        guard hasDisplayControlAccess, !Task.isCancelled else { return false }

        let status = controlWriteStatusByID[controlID]
        let requestWasSuperseded = nativeBrightnessRequestIDByDisplayID[displayKey].map {
            $0 != requestID
        } ?? false
        let requestedValueMatches = status?.requestedValue.map {
            abs($0 - requestedValue) < 0.0001
        } ?? false
        let readbackMatches = status?.confirmedValue.map {
            abs($0 - requestedValue) <= Self.nativeConfirmedWriteTolerance
        } ?? false
        return !requestWasSuperseded
            && requestedValueMatches
            && readbackMatches
            && status?.isWorking == false
            && status?.error == nil
    }

    func setNativeBrightness(_ normalizedValue: Double, for display: DimmableDisplay) {
        guard !isSessionSecuritySuspended, hasDisplayControlAccess else { return }
        guard Self.supportsNativeBrightness(for: display) else {
            lastError = L10n.format(
                "hardware.nativeBrightness.unsupported",
                "%@ bietet keine native macOS-Helligkeitssteuerung.",
                display.name
            )
            DiagnosticsEventStore.shared.recordError(source: "Hardware", message: lastError)
            return
        }

        let clampedValue = min(max(normalizedValue, 0), 1)
        let controlID = Self.nativeBrightnessControlID(display: display)
        let displayKey = Self.displayKey(for: display)
        let previousValue = nativeBrightnessByDisplayID[displayKey]
        nativeBrightnessRequestSerial &+= 1
        let requestID = nativeBrightnessRequestSerial

        nativeBrightnessWriteTasksByDisplayID[displayKey]?.cancel()
        nativeBrightnessRefreshTasksByDisplayID[displayKey]?.cancel()
        completeNativeBrightnessRefresh(displayKey: displayKey)
        captureNativeBrightnessRollbackValue(displayKey: displayKey, previousValue: previousValue)
        nativeBrightnessRequestIDByDisplayID[displayKey] = requestID
        nativeBrightnessByDisplayID[displayKey] = clampedValue
        beginControlWriteStatus(
            controlID: controlID,
            backendTitle: L10n.string("hardware.nativeBrightness.short", "Hardware"),
            requestedValue: clampedValue,
            confirmedValue: previousValue
        )
        workingControlID = controlID
        lastMessage = nil
        lastError = nil

        let brightnessService = nativeBrightnessService
        let limiter = rateLimiter
        // Detached tasks deliberately do not inherit task-local values. Carry
        // only the opaque permit that was authorized for this exact request;
        // every check still re-evaluates session and commercial access live.
        let recoveryPermit = WorkspaceFeatureRecoveryContext.permit
        nativeBrightnessWriteTasksByDisplayID[displayKey] = Task.detached(priority: .userInitiated) {
            do {
                try await Task.sleep(nanoseconds: Self.nativeBrightnessDebounceNanoseconds)
                try Task.checkCancellation()
                guard await self.hasDisplayControlAccess(using: recoveryPermit) else {
                    await self.abandonNativeBrightnessRequest(
                        displayKey: displayKey,
                        requestID: requestID,
                        controlID: controlID
                    )
                    return
                }
                await limiter.wait(for: "native-brightness-\(display.id)")
                try Task.checkCancellation()
                guard await self.hasDisplayControlAccess(using: recoveryPermit) else {
                    await self.abandonNativeBrightnessRequest(
                        displayKey: displayKey,
                        requestID: requestID,
                        controlID: controlID
                    )
                    return
                }
                try await brightnessService.setBrightness(clampedValue, for: display)
                guard await self.hasDisplayControlAccess(using: recoveryPermit) else {
                    await self.abandonNativeBrightnessRequest(
                        displayKey: displayKey,
                        requestID: requestID,
                        controlID: controlID
                    )
                    return
                }
                try await Task.sleep(nanoseconds: Self.nativeBrightnessReadbackDelayNanoseconds)
                try Task.checkCancellation()
                guard await self.hasDisplayControlAccess(using: recoveryPermit) else {
                    await self.abandonNativeBrightnessRequest(
                        displayKey: displayKey,
                        requestID: requestID,
                        controlID: controlID
                    )
                    return
                }
                let confirmedValue = try await brightnessService.brightness(for: display)
                try Task.checkCancellation()
                await self.finishNativeBrightnessRequest(
                    displayKey: displayKey,
                    requestID: requestID,
                    controlID: controlID,
                    displayName: display.name,
                    requestedValue: clampedValue,
                    confirmedValue: confirmedValue,
                    recoveryPermit: recoveryPermit
                )
            } catch is CancellationError {
                return
            } catch {
                guard await self.hasDisplayControlAccess(using: recoveryPermit) else {
                    await self.abandonNativeBrightnessRequest(
                        displayKey: displayKey,
                        requestID: requestID,
                        controlID: controlID
                    )
                    return
                }
                let actualValue = try? await brightnessService.brightness(for: display)
                await self.failNativeBrightnessRequest(
                    displayKey: displayKey,
                    requestID: requestID,
                    controlID: controlID,
                    actualValue: actualValue,
                    error: error,
                    recoveryPermit: recoveryPermit
                )
            }
        }
    }

    func refreshNativeBrightness(for displays: [DimmableDisplay]) {
        guard !isSessionSecuritySuspended, hasDisplayControlAccess else { return }
        let activeKeys = Set(displays.map(Self.displayKey(for:)))
        nativeBrightnessByDisplayID = nativeBrightnessByDisplayID.filter { activeKeys.contains($0.key) }
        cancelNativeBrightnessWritesForMissingDisplays(activeKeys: activeKeys)
        cancelNativeBrightnessRefreshesForMissingDisplays(activeKeys: activeKeys)

        for display in displays {
            scheduleNativeBrightnessRefresh(for: display)
        }
    }

    static func supportsNativeBrightness(for display: DimmableDisplay) -> Bool {
        display.isBuiltIn
    }

    private static let nativeBrightnessDebounceNanoseconds: UInt64 = 90_000_000
    private static let nativeBrightnessReadbackDelayNanoseconds: UInt64 = 160_000_000
    private static let nativeConfirmedWriteTolerance = 0.035

}
