import Foundation

extension DisplayHardwareStore {
    func scheduleSettledDDCControlReadback(
        _ feature: DDCVCPFeature,
        display: DimmableDisplay,
        knownMaximumValue: UInt16
    ) {
        guard !isSessionSecuritySuspended,
              hasDisplayControlAccess,
              feature.isSliderControl
        else {
            return
        }

        let controlID = Self.controlID(feature, display: display)
        ddcControlReadbackSerial &+= 1
        let readbackID = ddcControlReadbackSerial
        ddcControlReadbackIDByID[controlID] = readbackID
        ddcControlReadbackTasksByID[controlID]?.cancel()

        ddcControlReadbackTasksByID[controlID] = Task { @MainActor in
            do {
                try await Task.sleep(nanoseconds: Self.ddcControlSettledReadbackNanoseconds)
                try Task.checkCancellation()
                guard hasDisplayControlAccess else {
                    abandonDDCControlReadback(controlID: controlID, readbackID: readbackID)
                    return
                }
                await rateLimiter.wait(for: "ddc-vcp-readback-\(display.id)-\(feature.rawValue)")
                try Task.checkCancellation()
                guard hasDisplayControlAccess else {
                    abandonDDCControlReadback(controlID: controlID, readbackID: readbackID)
                    return
                }
                let value = try await ddcService.readVCPFeature(
                    displayID: display.id,
                    displayName: display.name,
                    feature: feature
                )
                guard hasDisplayControlAccess else {
                    abandonDDCControlReadback(controlID: controlID, readbackID: readbackID)
                    return
                }
                guard ddcControlReadbackIDByID[controlID] == readbackID else {
                    return
                }

                completeDDCControlReadback(controlID: controlID)
                applySettledReadback(
                    value,
                    feature: feature,
                    display: display,
                    knownMaximumValue: knownMaximumValue
                )
            } catch is CancellationError {
                return
            } catch {
                guard hasDisplayControlAccess else {
                    abandonDDCControlReadback(controlID: controlID, readbackID: readbackID)
                    return
                }
                guard ddcControlReadbackIDByID[controlID] == readbackID else {
                    return
                }

                completeDDCControlReadback(controlID: controlID)
                markDDCControlWriteUnconfirmed(
                    feature,
                    display: display,
                    confirmedValue: nil,
                    detail: error.localizedDescription
                )
            }
        }
    }

    func cancelDDCControlReadback(controlID: String) {
        ddcControlReadbackTasksByID[controlID]?.cancel()
        completeDDCControlReadback(controlID: controlID)
    }

    static let ddcControlSettledReadbackNanoseconds: UInt64 = 520_000_000

    private func applySettledReadback(
        _ value: DDCFeatureValue,
        feature: DDCVCPFeature,
        display: DimmableDisplay,
        knownMaximumValue: UInt16
    ) {
        let maximumValue = stableMaximumValue(
            previous: knownMaximumValue,
            returned: value.maximumValue,
            feature: feature
        )
        let currentValue = settledCurrentValue(
            returned: value.currentValue,
            returnedMaximum: value.maximumValue,
            confirmedMaximum: maximumValue,
            feature: feature
        )
        let confirmedNormalizedValue = DDCFeatureValue(
            feature: feature,
            currentValue: currentValue,
            maximumValue: maximumValue
        )
        .normalizedValue
        let controlID = Self.controlID(feature, display: display)
        let writeStatus = controlWriteStatusByID[controlID]
        let confirmedOutsideTargetTolerance = writeStatus?.requestedValue.map {
            abs($0 - confirmedNormalizedValue) > Self.ddcConfirmedWriteTolerance
        } ?? false
        let confirmedValueDidNotMove = if let requestedValue = writeStatus?.requestedValue,
                                          let initialValue = writeStatus?.initialConfirmedValue {
            abs(requestedValue - initialValue) > Self.ddcUnchangedWriteEpsilon
                && abs(confirmedNormalizedValue - initialValue) <= Self.ddcUnchangedWriteEpsilon
        } else {
            false
        }
        if confirmedOutsideTargetTolerance || confirmedValueDidNotMove {
            markDDCControlWriteUnconfirmed(
                feature,
                display: display,
                currentValue: currentValue,
                maximumValue: maximumValue,
                confirmedValue: confirmedNormalizedValue
            )
            return
        }

        replaceControlState(
            DDCControlState(
                feature: feature,
                capability: .writableConfirmed,
                backend: .ddcCI,
                currentValue: currentValue,
                maximumValue: maximumValue,
                message: nil
            ),
            for: display
        )
        updateControlWriteReadback(
            controlID: controlID,
            confirmedValue: confirmedNormalizedValue
        )
    }

    static let ddcUnchangedWriteEpsilon = 0.0001

    private func markDDCControlWriteUnconfirmed(
        _ feature: DDCVCPFeature,
        display: DimmableDisplay,
        currentValue: UInt16? = nil,
        maximumValue: UInt16? = nil,
        confirmedValue: Double?,
        detail: String? = nil
    ) {
        let message = detail.map {
            L10n.format(
                "hardware.ddc.writeConfirmationFailedWithDetail",
                "DDC/CI-Änderung konnte nicht bestätigt werden: %@",
                $0
            )
        } ?? L10n.string(
            "hardware.ddc.writeNotConfirmed",
            "DDC/CI antwortet, hat die Änderung aber nicht übernommen."
        )
        let controlID = Self.controlID(feature, display: display)
        replaceControlState(
            DDCControlState(
                feature: feature,
                capability: detail == nil ? .flaky : .temporarilyUnavailable,
                backend: .ddcCI,
                currentValue: currentValue,
                maximumValue: maximumValue,
                message: message
            ),
            for: display
        )
        failControlWriteStatus(controlID: controlID, confirmedValue: confirmedValue, error: message)
        lastMessage = nil
        lastError = message
        DiagnosticsEventStore.shared.recordError(source: "Hardware", message: message)
    }

    func settledCurrentValue(
        returned: UInt16,
        returnedMaximum: UInt16,
        confirmedMaximum: UInt16,
        feature: DDCVCPFeature
    ) -> UInt16 {
        guard feature.isSliderControl else {
            return returned
        }

        guard confirmedMaximum > 0 else {
            return returned
        }

        guard returnedMaximum > 0 else {
            return min(returned, confirmedMaximum)
        }

        if returnedMaximum == confirmedMaximum {
            return min(returned, confirmedMaximum)
        }

        let normalizedValue = min(max(Double(returned) / Double(returnedMaximum), 0), 1)
        return Self.sliderValue(normalizedValue, maximumValue: confirmedMaximum)
    }

    private func completeDDCControlReadback(controlID: String) {
        ddcControlReadbackTasksByID[controlID] = nil
        ddcControlReadbackIDByID[controlID] = nil
    }

    private func abandonDDCControlReadback(controlID: String, readbackID: UInt64) {
        guard ddcControlReadbackIDByID[controlID] == readbackID else { return }
        completeDDCControlReadback(controlID: controlID)
    }

}
