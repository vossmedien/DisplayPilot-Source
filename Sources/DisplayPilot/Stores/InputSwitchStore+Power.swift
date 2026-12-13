import Foundation

extension InputSwitchStore {
    func setPower(
        _ display: DimmableDisplay,
        isOn: Bool,
        strategy: DDCPhysicalPowerStrategy = .standby
    ) {
        guard !isSessionSecuritySuspended, !isWorking else {
            return
        }

        isWorking = true
        workingSourceID = powerWorkingID(for: display, isOn: isOn)
        lastMessage = nil
        lastError = nil
        let runtimeGeneration = captureFeatureRuntimeGeneration()

        hardwareActionTask = Task {
            do {
                let result: DisplayPowerResult
                if DisplayIdentity.knownIdentity(for: display) == .lg {
                    result = try await performLGPower(isOn: isOn, runtimeGeneration: runtimeGeneration)
                } else {
                    result = try await performDDCPower(
                        displayID: display.id,
                        displayName: display.name,
                        isOn: isOn,
                        strategy: strategy,
                        runtimeGeneration: runtimeGeneration
                    )
                }

                try requireFeatureRuntimeCurrent(runtimeGeneration, requiring: [.displayPower])
                apply(result)
                setPowerState(isOn ? .on : .off, for: powerStateID(for: display))
            } catch {
                if isFeatureRuntimeCurrent(runtimeGeneration) { handleInputError(error) }
            }

            guard isFeatureRuntimeCurrent(runtimeGeneration) else { return }
            isWorking = false
            workingSourceID = nil
        }
    }

    func setConfiguredLGPower(isOn: Bool) {
        guard !isSessionSecuritySuspended, !isWorking else {
            return
        }

        isWorking = true
        workingSourceID = lgPowerWorkingID(isOn: isOn)
        lastMessage = nil
        lastError = nil
        let runtimeGeneration = captureFeatureRuntimeGeneration()

        hardwareActionTask = Task {
            do {
                let result = try await performLGPower(isOn: isOn, runtimeGeneration: runtimeGeneration)
                try requireFeatureRuntimeCurrent(runtimeGeneration, requiring: [.displayPower])
                apply(result)
                setPowerState(isOn ? .on : .off, for: Self.lgPowerStateID)
            } catch {
                if isFeatureRuntimeCurrent(runtimeGeneration) { handleInputError(error) }
            }

            guard isFeatureRuntimeCurrent(runtimeGeneration) else { return }
            isWorking = false
            workingSourceID = nil
        }
    }

    func setPower(
        _ identity: DisplayIdentity,
        isOn: Bool,
        strategy: DDCPhysicalPowerStrategy = .standby
    ) {
        guard !isSessionSecuritySuspended, !isWorking else {
            return
        }

        isWorking = true
        let targetID = powerStateID(for: identity)
        workingSourceID = powerWorkingID(for: targetID, isOn: isOn)
        lastMessage = nil
        lastError = nil
        let runtimeGeneration = captureFeatureRuntimeGeneration()

        hardwareActionTask = Task {
            do {
                let result: DisplayPowerResult
                if identity.id == DisplayIdentity.lg.id {
                    result = try await performLGPower(isOn: isOn, runtimeGeneration: runtimeGeneration)
                } else {
                    result = try await performDDCPower(
                        identity: identity,
                        isOn: isOn,
                        strategy: strategy,
                        runtimeGeneration: runtimeGeneration
                    )
                }

                try requireFeatureRuntimeCurrent(runtimeGeneration, requiring: [.displayPower])
                apply(result)
                setPowerState(isOn ? .on : .off, for: targetID)
            } catch {
                if isFeatureRuntimeCurrent(runtimeGeneration) { handleInputError(error) }
            }

            guard isFeatureRuntimeCurrent(runtimeGeneration) else { return }
            isWorking = false
            workingSourceID = nil
        }
    }

}
