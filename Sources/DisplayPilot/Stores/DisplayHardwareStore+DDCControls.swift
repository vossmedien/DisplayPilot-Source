import Foundation

extension DisplayHardwareStore {
    @discardableResult
    func setDDCControlAwaitingWrite(
        _ feature: DDCVCPFeature,
        normalizedValue: Double,
        for display: DimmableDisplay
    ) async -> Bool {
        guard hasDisplayControlAccess else { return false }
        let controlID = Self.controlID(feature, display: display)
        let requestedValue = min(max(normalizedValue, 0), 1)
        setDDCControl(feature, normalizedValue: requestedValue, for: display)

        guard let requestID = ddcControlRequestIDByID[controlID],
              let writeTask = ddcControlWriteTasksByID[controlID]
        else {
            return false
        }

        await writeTask.value
        guard hasDisplayControlAccess else { return false }
        if let readbackTask = ddcControlReadbackTasksByID[controlID] {
            await readbackTask.value
        }
        guard hasDisplayControlAccess, !Task.isCancelled else {
            return false
        }

        let status = controlWriteStatusByID[controlID]
        let requestWasSuperseded = ddcControlRequestIDByID[controlID].map { $0 != requestID } ?? false
        let requestedValueMatches = status?.requestedValue.map { abs($0 - requestedValue) < 0.0001 } ?? false
        let readbackMatches = status.flatMap { status in
            guard let requestedValue = status.requestedValue,
                  let confirmedValue = status.confirmedValue
            else {
                return false
            }

            return abs(requestedValue - confirmedValue) <= Self.ddcConfirmedWriteTolerance
        } ?? false
        return !requestWasSuperseded
            && requestedValueMatches
            && readbackMatches
            && status?.isWorking == false
            && status?.error == nil
    }

    func setDDCControl(
        _ feature: DDCVCPFeature,
        normalizedValue: Double,
        for display: DimmableDisplay
    ) {
        guard !isSessionSecuritySuspended, hasDisplayControlAccess else { return }
        guard let previousState = controlState(feature, for: display),
              previousState.isWritable
        else {
            lastError = L10n.format(
                "input.error.ddcUnsupportedControl",
                "%@ unterstützt %@ per DDC/CI nicht zuverlässig.",
                display.name,
                feature.title
            )
            DiagnosticsEventStore.shared.recordError(source: "Hardware", message: lastError)
            return
        }

        let previousMaximumValue = previousState.maximumValue
        let maximumValue = previousMaximumValue ?? feature.defaultMaximum
        let clampedValue = min(max(normalizedValue, 0), 1)
        let requestedValue = Self.sliderValue(clampedValue, maximumValue: maximumValue)
        let rawValue = Self.ddcWriteValue(
            clampedValue,
            maximumValue: previousMaximumValue,
            feature: feature
        )
        let controlID = Self.controlID(feature, display: display)
        ddcControlRequestSerial &+= 1
        let requestID = ddcControlRequestSerial

        ddcControlWriteTasksByID[controlID]?.cancel()
        cancelDDCControlReadback(controlID: controlID)
        captureDDCRollbackState(controlID: controlID, display: display, state: previousState)
        ddcControlRequestIDByID[controlID] = requestID
        beginControlWriteStatus(
            controlID: controlID,
            backendTitle: DisplayCapabilityBackend.ddcCI.title,
            requestedValue: clampedValue,
            confirmedValue: previousState.normalizedValue
        )
        replaceControlState(
            DDCControlState(
                feature: feature,
                capability: .writableConfirmed,
                backend: .ddcCI,
                currentValue: requestedValue,
                maximumValue: maximumValue,
                message: nil
            ),
            for: display
        )
        workingControlID = controlID
        lastMessage = nil
        lastError = nil

        ddcControlWriteTasksByID[controlID] = Task { @MainActor in
            do {
                try await Task.sleep(nanoseconds: Self.ddcControlDebounceNanoseconds)
                try Task.checkCancellation()
                guard hasDisplayControlAccess else {
                    abandonDDCControlRequest(controlID: controlID, requestID: requestID)
                    return
                }
                await rateLimiter.wait(for: "ddc-vcp-\(display.id)-\(feature.rawValue)")
                try Task.checkCancellation()
                guard hasDisplayControlAccess else {
                    abandonDDCControlRequest(controlID: controlID, requestID: requestID)
                    return
                }
                let startedAt = DisplayPerformanceTimer.now()
                DisplayPilotLog.performance.info("DDC-Command start feature \(feature.rawValue, privacy: .public)")
                let value = try await ddcService.setVCPFeature(
                    displayID: display.id,
                    displayName: display.name,
                    feature: feature,
                    value: rawValue
                )
                guard hasDisplayControlAccess else {
                    abandonDDCControlRequest(controlID: controlID, requestID: requestID)
                    return
                }
                guard ddcControlRequestIDByID[controlID] == requestID else {
                    return
                }

                completeDDCControlRequest(controlID: controlID)
                let confirmedMaximumValue = stableMaximumValue(
                    previous: previousMaximumValue,
                    returned: value.maximumValue,
                    feature: feature
                )
                let confirmedCurrentValue = stableCurrentValue(
                    previous: previousState.currentValue,
                    previousMaximum: previousMaximumValue,
                    requested: requestedValue,
                    returned: value.currentValue,
                    returnedMaximum: value.maximumValue,
                    confirmedMaximum: confirmedMaximumValue,
                    feature: feature
                )
                replaceControlState(
                    DDCControlState(
                        feature: feature,
                        capability: .writableConfirmed,
                        backend: .ddcCI,
                        currentValue: confirmedCurrentValue,
                        maximumValue: confirmedMaximumValue,
                        message: nil
                    ),
                    for: display
                )
                let confirmedNormalizedValue = DDCFeatureValue(
                    feature: feature,
                    currentValue: confirmedCurrentValue,
                    maximumValue: confirmedMaximumValue
                )
                .normalizedValue
                scheduleSettledDDCControlReadback(
                    feature,
                    display: display,
                    knownMaximumValue: confirmedMaximumValue
                )
                lastMessage = L10n.format(
                    "hardware.ddc.applied",
                    "%@ für %@ gesetzt.",
                    feature.title,
                    display.name
                )
                finishControlWriteStatus(
                    controlID: controlID,
                    confirmedValue: confirmedNormalizedValue,
                    message: lastMessage
                )
                DiagnosticsEventStore.shared.recordInfo(source: "Hardware", message: lastMessage)
                let elapsed = DisplayPerformanceTimer.formattedElapsedMilliseconds(since: startedAt)
                DisplayPilotLog.performance.info("DDC-Command completed feature \(feature.rawValue, privacy: .public) in \(elapsed, privacy: .public) ms")
            } catch is CancellationError {
                return
            } catch {
                guard hasDisplayControlAccess else {
                    abandonDDCControlRequest(controlID: controlID, requestID: requestID)
                    return
                }
                guard ddcControlRequestIDByID[controlID] == requestID else {
                    return
                }

                completeDDCControlRequest(controlID: controlID)
                replaceControlState(
                    DDCControlState(
                        feature: feature,
                        capability: DDCInputSwitchingService.capability(forDDCError: error),
                        backend: .ddcCI,
                        currentValue: nil,
                        maximumValue: nil,
                        message: error.localizedDescription
                    ),
                    for: display
                )
                lastError = error.localizedDescription
                failControlWriteStatus(controlID: controlID, confirmedValue: nil, error: error.localizedDescription)
                DiagnosticsEventStore.shared.recordError(source: "Hardware", message: lastError)
                let redactedError = PrivacyRedactor.redactSensitiveText(error.localizedDescription)
                DisplayPilotLog.performance.error("DDC-Command failed feature \(feature.rawValue, privacy: .public): \(redactedError, privacy: .public)")
            }
        }
    }

    private static let ddcControlDebounceNanoseconds: UInt64 = 70_000_000
    static let ddcConfirmedWriteTolerance = 0.025
}
