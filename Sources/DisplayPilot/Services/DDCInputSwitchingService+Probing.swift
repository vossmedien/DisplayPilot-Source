import CoreGraphics
import DisplayHardwareIPC

extension DDCInputSwitchingService {
    func probeControls(
        displays: [DimmableDisplay],
        features: [DDCVCPFeature] = DDCVCPFeature.allCases
    ) async -> [String: [DDCControlState]] {
        var statesByDisplayID: [String: [DDCControlState]] = [:]

        for display in displays {
            let displayKey = Self.displayKey(for: display)
            guard !display.isBuiltIn else {
                statesByDisplayID[displayKey] = unsupportedBuiltInStates(for: features)
                continue
            }

            var states: [DDCControlState] = []
            for feature in features {
                do {
                    let value = try await readVCPFeature(
                        displayID: display.id,
                        displayName: display.name,
                        feature: feature
                    )
                    states.append(await probedControlState(
                        display: display,
                        feature: feature,
                        originalValue: value
                    ))
                } catch {
                    states.append(failedControlState(feature: feature, error: error))
                }
            }

            statesByDisplayID[displayKey] = states
        }

        return statesByDisplayID
    }

    func probe(displays: [DisplayIdentity]) async -> [DDCBridgeDiagnostic] {
        await withTaskGroup(of: (Int, DDCBridgeDiagnostic).self) { group in
            for (index, display) in displays.enumerated() {
                group.addTask {
                guard let descriptor = descriptor(for: display) else {
                    return (index, DDCBridgeDiagnostic(
                        display: display,
                        vendorID: nil,
                        productID: nil,
                        serialNumber: nil,
                        statusCode: nil,
                        busCount: 0
                    ))
                }
                    return (index, await diagnostic(display: display, descriptor: descriptor))
                }
            }
            var indexed: [(Int, DDCBridgeDiagnostic)] = []
            for await result in group {
                indexed.append(result)
            }
            return indexed.sorted { $0.0 < $1.0 }.map(\.1)
        }
    }

    func probe(displays: [DimmableDisplay]) async -> [DDCBridgeDiagnostic] {
        await withTaskGroup(of: (Int, DDCBridgeDiagnostic).self) { group in
            for (index, display) in displays.enumerated() {
                group.addTask {
                    let identity = DisplayIdentity.identity(for: display)
                    do {
                        let descriptor = try descriptor(for: display.id, displayName: display.name)
                        return (index, await diagnostic(display: identity, descriptor: descriptor))
                    } catch {
                        return (index, DDCBridgeDiagnostic(
                        display: identity,
                        vendorID: nil,
                        productID: nil,
                        serialNumber: nil,
                        statusCode: DisplayHardwareStatus.invalidArgument,
                            busCount: 0
                        ))
                    }
                }
            }
            var indexed: [(Int, DDCBridgeDiagnostic)] = []
            for await result in group {
                indexed.append(result)
            }
            return indexed.sorted { $0.0 < $1.0 }.map(\.1)
        }
    }

    private func diagnostic(
        display: DisplayIdentity,
        descriptor: DDCDisplayDescriptor
    ) async -> DDCBridgeDiagnostic {
        let probeResult = await bridgeClient.probeDisplay(
            busIdentifier: descriptor.busIdentifier,
            vendorID: descriptor.vendorID,
            productID: descriptor.productID,
            serialNumber: descriptor.serialNumber
        )

        return DDCBridgeDiagnostic(
            display: display,
            vendorID: descriptor.vendorID,
            productID: descriptor.productID,
            serialNumber: descriptor.serialNumber,
            statusCode: probeResult.status,
            busCount: probeResult.busCount
        )
    }

    private func unsupportedBuiltInStates(for features: [DDCVCPFeature]) -> [DDCControlState] {
        features.map { feature in
            DDCControlState(
                feature: feature,
                capability: .unsupported,
                backend: .unsupported,
                currentValue: nil,
                maximumValue: nil,
                message: L10n.string(
                    "hardware.ddc.unsupportedBuiltIn",
                    "Das interne Display bietet keine DDC/CI-Steuerung."
                )
            )
        }
    }

    private func failedControlState(
        feature: DDCVCPFeature,
        error: Error
    ) -> DDCControlState {
        DDCControlState(
            feature: feature,
            capability: capability(forDDCError: error),
            backend: .ddcCI,
            currentValue: nil,
            maximumValue: nil,
            message: error.localizedDescription
        )
    }
}
