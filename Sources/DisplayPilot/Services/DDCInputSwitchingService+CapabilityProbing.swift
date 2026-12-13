import DisplayHardwareIPC
import Foundation

extension DDCInputSwitchingService {
    func probedControlState(
        display: DimmableDisplay,
        feature: DDCVCPFeature,
        originalValue: DDCFeatureValue
    ) async -> DDCControlState {
        guard feature.permitsReversibleWriteProbe else {
            return controlState(
                feature: feature,
                capability: .readable,
                value: originalValue,
                message: L10n.string(
                    "hardware.ddc.readableNoAutomaticWriteProbe",
                    "Lesbar; aus Sicherheitsgründen nicht automatisch schreibgeprüft."
                )
            )
        }
        guard let target = reversibleProbeTarget(for: originalValue) else {
            return readableOnlyState(feature: feature, value: originalValue)
        }

        let descriptor: DDCDisplayDescriptor
        do {
            descriptor = try directDescriptorProvider(display.id, display.name)
        } catch {
            return controlState(
                feature: feature,
                capability: capability(forDDCError: error),
                value: originalValue,
                message: error.localizedDescription
            )
        }
        guard !Task.isCancelled else {
            return readableOnlyState(feature: feature, value: originalValue)
        }

        let result = await bridgeClient.probeVCPWrite(
            busIdentifier: descriptor.busIdentifier,
            vendorID: descriptor.vendorID,
            productID: descriptor.productID,
            serialNumber: descriptor.serialNumber,
            feature: feature.rawValue,
            originalValue: originalValue.currentValue,
            probeValue: target,
            settleNanoseconds: probeSettleNanoseconds
        )
        if result.status == DisplayHardwareStatus.operationSuperseded {
            return readableOnlyState(feature: feature, value: originalValue)
        }
        let restoreIsSafe = result.restoreStatus == DisplayHardwareStatus.operationSuperseded
            || (result.restoreStatus == DisplayHardwareStatus.success
                && result.restoredValue == originalValue.currentValue)
        guard restoreIsSafe
        else {
            return controlState(
                feature: feature,
                capability: .flaky,
                value: originalValue,
                message: restorationFailureMessage(status: result.restoreStatus)
            )
        }

        guard result.status == DisplayHardwareStatus.success else {
            let error = InputSwitchError.ddcOperationFailed(result.status)
            let capability = capability(forDDCError: error)
            return controlState(
                feature: feature,
                capability: capability == .unsupported ? .readable : capability,
                value: originalValue,
                message: error.localizedDescription
            )
        }
        guard let probedValue = result.probedValue,
              probedValue != originalValue.currentValue
        else {
            return readableOnlyState(feature: feature, value: originalValue)
        }
        return controlState(
            feature: feature,
            capability: .writableConfirmed,
            value: originalValue,
            message: nil
        )
    }

    private func readableOnlyState(
        feature: DDCVCPFeature,
        value: DDCFeatureValue
    ) -> DDCControlState {
        controlState(
            feature: feature,
            capability: .readable,
            value: value,
            message: L10n.string(
                "hardware.ddc.readableOnly",
                "Lesbar, aber eine reversible Änderung wurde nicht bestätigt."
            )
        )
    }

    private func controlState(
        feature: DDCVCPFeature,
        capability: DDCCapabilityState,
        value: DDCFeatureValue,
        message: String?
    ) -> DDCControlState {
        DDCControlState(
            feature: feature,
            capability: capability,
            backend: .ddcCI,
            currentValue: value.currentValue,
            maximumValue: value.maximumValue,
            message: message
        )
    }

    private func reversibleProbeTarget(for value: DDCFeatureValue) -> UInt16? {
        guard value.maximumValue > 0 else { return nil }
        let delta = max(1, Int((Double(value.maximumValue) * 0.01).rounded()))
        let current = Int(value.currentValue)
        let maximum = Int(value.maximumValue)
        if current + delta <= maximum { return UInt16(current + delta) }
        if current - delta >= 0 { return UInt16(current - delta) }
        return nil
    }

    private func restorationFailureMessage(status: Int32) -> String {
        if status != DisplayHardwareStatus.success {
            let error = InputSwitchError.ddcOperationFailed(status)
            return L10n.format(
                "hardware.ddc.restoreFailedWithDetail",
                "Der Ausgangswert konnte nicht bestätigt wiederhergestellt werden: %@",
                error.localizedDescription
            )
        }
        return L10n.string(
            "hardware.ddc.restoreFailed",
            "Der Ausgangswert konnte nicht bestätigt wiederhergestellt werden."
        )
    }
}
