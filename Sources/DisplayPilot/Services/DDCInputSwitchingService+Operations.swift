import CoreGraphics
import DisplayHardwareIPC

extension DDCInputSwitchingService {
    func switchInput(
        display: DisplayIdentity,
        source: DisplayInputSource
    ) async throws -> InputSwitchResult {
        guard let sourceValue = UInt16(source.value.replacingOccurrences(of: "0x", with: ""), radix: 16) else {
            throw InputSwitchError.invalidDDCInputValue(source.value)
        }

        guard let descriptor = descriptor(for: display) else {
            throw InputSwitchError.ddcDisplayNotConnected(display.name)
        }

        try await performDDCStatusOperation(displayName: display.name) {
            let status = await bridgeClient.setVCPFeature(
                busIdentifier: descriptor.busIdentifier,
                vendorID: descriptor.vendorID,
                productID: descriptor.productID,
                serialNumber: descriptor.serialNumber,
                feature: 0x60,
                value: sourceValue
            )
            return (status, ())
        }

        return InputSwitchResult(
            message: "\(display.name) Input \(source.title) gesendet.",
            clientKey: nil
        )
    }

    func setPower(
        display: DisplayIdentity,
        isOn: Bool,
        strategy: DDCPhysicalPowerStrategy = .standby
    ) async throws -> DisplayPowerResult {
        guard let descriptor = descriptor(for: display) else {
            throw InputSwitchError.ddcDisplayNotConnected(display.name)
        }

        return try await setPower(
            descriptor: descriptor,
            displayName: display.name,
            isOn: isOn,
            strategy: strategy
        )
    }

    func currentInput(display: DisplayIdentity) async throws -> UInt16 {
        guard let descriptor = descriptor(for: display) else {
            throw InputSwitchError.ddcDisplayNotConnected(display.name)
        }

        return try await performDDCStatusOperation(displayName: display.name) {
            let result = await bridgeClient.getInputSource(
                busIdentifier: descriptor.busIdentifier,
                vendorID: descriptor.vendorID,
                productID: descriptor.productID,
                serialNumber: descriptor.serialNumber
            )
            return (result.status, result.source)
        }
    }

    func readVCPFeature(
        displayID: CGDirectDisplayID,
        displayName: String,
        feature: DDCVCPFeature
    ) async throws -> DDCFeatureValue {
        let descriptor = try descriptor(for: displayID, displayName: displayName)
        return try await performDDCStatusOperation(displayName: displayName) {
            let result = await bridgeClient.getVCPFeatureWithMax(
                busIdentifier: descriptor.busIdentifier,
                vendorID: descriptor.vendorID,
                productID: descriptor.productID,
                serialNumber: descriptor.serialNumber,
                feature: feature.rawValue
            )
            return (result.status, DDCFeatureValue(
                feature: feature,
                currentValue: result.currentValue,
                maximumValue: result.maximumValue > 0 ? result.maximumValue : feature.defaultMaximum
            ))
        }
    }

    func setVCPFeature(
        displayID: CGDirectDisplayID,
        displayName: String,
        feature: DDCVCPFeature,
        value: UInt16
    ) async throws -> DDCFeatureValue {
        let descriptor = try descriptor(for: displayID, displayName: displayName)
        let clampedValue = value
        try await performDDCStatusOperation(displayName: displayName) {
            let status = await bridgeClient.setVCPFeature(
                busIdentifier: descriptor.busIdentifier,
                vendorID: descriptor.vendorID,
                productID: descriptor.productID,
                serialNumber: descriptor.serialNumber,
                feature: feature.rawValue,
                value: clampedValue
            )
            return (status, ())
        }

        try? await Task.sleep(nanoseconds: 80_000_000)
        return try await readVCPFeature(
            displayID: displayID,
            displayName: displayName,
            feature: feature
        )
    }

    func setPower(
        displayID: CGDirectDisplayID,
        displayName: String,
        isOn: Bool,
        strategy: DDCPhysicalPowerStrategy = .standby
    ) async throws -> DisplayPowerResult {
        let descriptor = try descriptor(for: displayID, displayName: displayName)
        return try await setPower(
            descriptor: descriptor,
            displayName: displayName,
            isOn: isOn,
            strategy: strategy
        )
    }

    private func setPower(
        descriptor: DDCDisplayDescriptor,
        displayName: String,
        isOn: Bool,
        strategy: DDCPhysicalPowerStrategy
    ) async throws -> DisplayPowerResult {
        let powerModeVCP: UInt8 = 0xD6
        let powerValue: UInt16 = isOn ? 0x01 : strategy.offVCPValue
        try await performDDCStatusOperation(displayName: displayName) {
            let status = await bridgeClient.setVCPFeature(
                busIdentifier: descriptor.busIdentifier,
                vendorID: descriptor.vendorID,
                productID: descriptor.productID,
                serialNumber: descriptor.serialNumber,
                feature: powerModeVCP,
                value: powerValue
            )
            return (status, ())
        }

        return DisplayPowerResult(
            message: isOn
                ? L10n.format("power.ddc.on.sent", "%@ Einschalten gesendet.", displayName)
                : offMessage(displayName: displayName, strategy: strategy),
            clientKey: nil
        )
    }
}
