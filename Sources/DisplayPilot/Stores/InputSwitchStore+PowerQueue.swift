import Foundation

extension InputSwitchStore {
    @discardableResult
    func setPowerStates(
        _ statesByDisplayID: [String: DisplayPowerCommandState],
        displays: [DimmableDisplay]
    ) -> Int {
        guard !isSessionSecuritySuspended else { return 0 }
        let targets = powerTargets(from: statesByDisplayID, displays: displays)
        guard !targets.isEmpty else { return 0 }
        let runtimeGeneration = captureFeatureRuntimeGeneration()
        hardwareActionTask = Task {
            await performQueuedPowerTargets(targets, runtimeGeneration: runtimeGeneration)
        }
        return targets.count
    }

    @discardableResult
    func setPowerStatesAwaitingCompletion(
        _ statesByDisplayID: [String: DisplayPowerCommandState],
        displays: [DimmableDisplay]
    ) async -> Int {
        guard !isSessionSecuritySuspended else { return 0 }
        let targets = powerTargets(from: statesByDisplayID, displays: displays)
        guard !targets.isEmpty else { return 0 }
        let runtimeGeneration = captureFeatureRuntimeGeneration()
        await performQueuedPowerTargets(targets, runtimeGeneration: runtimeGeneration)
        return isFeatureRuntimeCurrent(runtimeGeneration) ? targets.count : 0
    }

    private func performQueuedPowerTargets(
        _ targets: [PowerProfileTarget],
        runtimeGeneration: UInt64
    ) async {
        await waitUntilIdleForQueuedPower()
        guard isFeatureRuntimeCurrent(runtimeGeneration), !isWorking else {
            if isFeatureRuntimeCurrent(runtimeGeneration) {
                lastError = L10n.string(
                    "power.profile.busy",
                    "Power-Befehle konnten nicht gestartet werden, weil DisplayPilot noch arbeitet."
                )
                recordInputError()
            }
            return
        }

        isWorking = true
        workingSourceID = "power-profile"
        lastMessage = nil
        lastError = nil
        var switchedCount = 0
        var failures: [String] = []

        for target in targets {
            guard isFeatureRuntimeCurrent(runtimeGeneration) else { break }
            workingSourceID = powerWorkingID(for: target.id, isOn: target.state == .on)
            do {
                let result = try await performPowerTarget(target, runtimeGeneration: runtimeGeneration)
                try requireFeatureRuntimeCurrent(runtimeGeneration, requiring: [.displayPower])
                apply(result)
                setPowerState(target.state, for: target.id)
                switchedCount += 1
            } catch {
                if isFeatureRuntimeCurrent(runtimeGeneration) {
                    flagLGPermissionRepairIfNeeded(error)
                    failures.append("\(target.title): \(error.localizedDescription)")
                }
            }
        }

        guard isFeatureRuntimeCurrent(runtimeGeneration) else { return }
        finishQueuedPower(switchedCount: switchedCount, failures: failures)
        isWorking = false
        workingSourceID = nil
    }

    private func performPowerTarget(
        _ target: PowerProfileTarget,
        runtimeGeneration: UInt64
    ) async throws -> DisplayPowerResult {
        switch target.kind {
        case .configuredLG:
            return try await performLGPower(
                isOn: target.state == .on,
                runtimeGeneration: runtimeGeneration
            )
        case .display(let display):
            if DisplayIdentity.knownIdentity(for: display) == .lg {
                return try await performLGPower(
                    isOn: target.state == .on,
                    runtimeGeneration: runtimeGeneration
                )
            }
            return try await performDDCPower(
                displayID: display.id,
                displayName: display.name,
                isOn: target.state == .on,
                strategy: physicalPowerStrategy(for: display),
                runtimeGeneration: runtimeGeneration
            )
        }
    }

    private func finishQueuedPower(switchedCount: Int, failures: [String]) {
        if switchedCount > 0 {
            lastMessage = L10n.format("power.profile.sent", "%d Power-Befehle gesendet.", switchedCount)
            if !failures.isEmpty {
                lastError = L10n.format(
                    "power.profile.partial",
                    "%d Power-Befehle gesendet, Fehler: %@",
                    switchedCount,
                    failures.joined(separator: " · ")
                )
            }
        } else if let firstFailure = failures.first {
            lastError = firstFailure
        } else {
            lastError = L10n.string(
                "power.profile.none",
                "Für dieses Workspace-Profil ist kein schaltbarer Monitor-Power-Zustand hinterlegt."
            )
        }
        recordInputInfo()
        recordInputError()
    }
}
