import Foundation

extension WorkspaceAutopilotStore {
    func preflight(_ step: WorkspaceAutopilotStep) async -> WorkspaceScenePreflightDecision {
        switch step.operation {
        case .displayPreset(let id):
            guard DisplayPreset.preset(withID: id) != nil else { return unsupported(copy("preflight.displayMissing", "Das Display-Layout fehlt.")) }
            guard undoSnapshot?.displayPresetID.flatMap(DisplayPreset.preset(withID:)) != nil else {
                return denied(copy("preflight.displayRestoreMissing", "Das aktuelle Display-Layout kann nicht sicher wiederhergestellt werden."))
            }
        case .inputRoute(let id):
            guard let route = inputSwitchStore.routingProfile(withID: id) else { return unsupported(copy("preflight.inputMissing", "Die Eingangsroute fehlt.")) }
            let devices = inputSwitchStore.connectedDevices(for: dimmingStore.displays)
            guard !devices.isEmpty else { return unsupported(copy("preflight.inputNoDisplay", "Kein verbundener Monitor kann Eingänge schalten.")) }
            guard inputSwitchStore.routePlan(for: route, devices: devices).steps.allSatisfy({ $0.state == .ready }) else {
                return unsupported(copy("preflight.inputIncomplete", "Mindestens ein Monitor hat kein vollständiges Eingangsziel."))
            }
            guard devices.allSatisfy(inputCapabilityIsConfirmed) else {
                return unsupported(copy("preflight.inputUnconfirmed", "Mindestens ein Monitor hat noch keine bestätigte Eingangsfunktion."))
            }
            let currentInputs: [String: String]
            do {
                currentInputs = try await confirmedCurrentInputs(devices: devices)
            } catch {
                return denied(copy("preflight.inputRestoreMissing", "Die aktuellen Monitor-Eingänge sind nicht vollständig gelesen; eine sichere Wiederherstellung ist nicht möglich."))
            }
            inputRestoreSourceIDsByStepID[step.id] = currentInputs
            for (deviceID, sourceID) in currentInputs {
                undoSnapshot?.inputSourceIDByDeviceID[deviceID] = sourceID
            }
        case .scaling(let values):
            let targets = mappedDisplays(values)
            guard targets.allSatisfy({ display, optionID in
                scalingStore.options(for: display).contains { $0.id == optionID }
            }), !targets.isEmpty else {
                return unsupported(copy("preflight.scalingUnavailable", "Ein gespeicherter Skalierungs- oder Bildratenmodus ist nicht verfügbar."))
            }
            let restoreValues = scalingRestoreValues(for: targets)
            guard restoreValues.count == targets.count else {
                return denied(copy("preflight.scalingRestoreMissing", "Die aktuellen Skalierungs- oder Bildratenmodi sind nicht vollständig lesbar."))
            }
            scalingRestoreValuesByStepID[step.id] = restoreValues
        case .brightness(let values):
            let targets = mappedBrightnessDisplays(values)
            guard !targets.isEmpty else { return unsupported(copy("preflight.brightnessMissing", "Kein gespeichertes Helligkeitsziel passt zu einem verbundenen Display.")) }
            let restoreValues = brightnessRestoreValues(for: targets)
            guard restoreValues.count == targets.count else {
                return denied(copy("preflight.brightnessRestoreMissing", "Die aktuellen Helligkeitswerte sind nicht vollständig als Wiederherstellungspunkt verfügbar."))
            }
            brightnessRestoreValuesByStepID[step.id] = restoreValues
            let backends = Set(targets.map { dimmingStore.brightnessBackendTitle(for: $0.0.id) })
            return ready(copy("preflight.brightnessReady", "Helligkeit kann kontrolliert angewendet werden."), diagnostics: ["backends=\(backends.sorted().joined(separator: ","))"])
        case .power(let values):
            let targets = resolvedPowerTargets(values)
            guard !targets.isEmpty, targets.allSatisfy({ powerCapabilityIsConfirmed($0) }) else {
                return unsupported(copy("preflight.powerUnconfirmed", "Der Monitor-Stromstatus ist nicht als zuverlässig steuerbar bestätigt."))
            }
            let currentPower = inputSwitchStore.capturedPowerStates(for: dimmingStore.displays)
            for target in targets where undoSnapshot?.powerStateByDisplayID[target.id] == nil {
                if let baseline = currentPower[target.id] {
                    undoSnapshot?.powerStateByDisplayID[target.id] = baseline
                }
            }
            guard targets.allSatisfy({ undoSnapshot?.powerStateByDisplayID[$0.id] != nil }) else {
                return denied(copy("preflight.powerRestoreMissing", "Der aktuelle Stromstatus ist nicht vollständig bekannt; eine sichere Wiederherstellung ist nicht möglich."))
            }
            powerTargetStatesByStepID[step.id] = Dictionary(
                uniqueKeysWithValues: targets.map { ($0.id, $0.state) }
            )
            powerRestoreStatesByStepID[step.id] = Dictionary(
                uniqueKeysWithValues: targets.compactMap { target in
                    (undoSnapshot?.powerStateByDisplayID[target.id]).map { (target.id, $0) }
                }
            )
        case .launch(let item):
            guard item.isSafeSceneTarget else { return denied(copy("preflight.targetDenied", "Dieses Ziel ist in einer Szene nicht erlaubt.")) }
            do {
                try applicationService.preflight(item)
            } catch WorkspaceApplicationError.applicationMissing,
                    WorkspaceApplicationError.invalidTarget {
                return unsupported(copy("preflight.targetMissing", "Das Ziel oder seine zugeordnete App ist nicht verfügbar."))
            } catch {
                return denied(copy("preflight.targetDenied", "Dieses Ziel ist in einer Szene nicht erlaubt."))
            }
        case .windowLayout:
            guard windowLayoutStore.hasAccessibilityPermission else {
                return denied(copy("preflight.windowPermission", "Fenster können ohne Bedienungshilfen-Zugriff nicht sicher geprüft werden."))
            }
            guard undoSnapshot?.windowLayout != nil else {
                return denied(copy("preflight.windowRestoreMissing", "Das aktuelle Fensterlayout konnte nicht als Wiederherstellungspunkt erfasst werden."))
            }
        case .windowSwitcher, .menuBar, .clipboardRules, .presentation, .alwaysAwake:
            break
        case .appAction(let action):
            do {
                try await applicationService.preflight(action)
            } catch WorkspaceApplicationError.applicationNotRunning {
                return .unsupported(copy("preflight.appNotRunning", "Die App läuft nicht; es ist keine Änderung nötig."), diagnostics: ["preflight=notRunning"])
            } catch WorkspaceApplicationError.unsavedDocuments {
                return denied(copy("preflight.unsaved", "Die App hat ungespeicherte Dokumente und wird nicht beendet."))
            } catch WorkspaceApplicationError.documentStateUnavailable {
                return denied(copy("preflight.documentsUnknown", "Der Dokumentzustand der App ist nicht verlässlich prüfbar; sie wird nicht beendet."))
            } catch {
                return denied(copy("preflight.appDenied", "Die App-Aktion kann nicht sicher vorbereitet werden."), diagnostics: [
                    "preflightError=\(PrivacyRedactor.redactSensitiveText(error.localizedDescription))"
                ])
            }
        case .automationRules(let ids):
            guard Set(ids).isSubset(of: automationClient.availableRuleIDs) else {
                return unsupported(copy("preflight.automationMissing", "Mindestens eine ausgewählte Automation ist nicht mehr vorhanden."))
            }
        case .appVolumes:
            guard AppVolumeStore.shared?.isAvailable == true else {
                return unsupported(copy("preflight.appVolumeUnavailable", "Lautstärke pro App ist ausgeschaltet."))
            }
        case .audioOutput:
            return unsupported(copy("preflight.audioUnavailable", "Audio-Ausgabe ist ohne verifizierbaren Systemdienst nicht verfügbar."))
        case .focusShortcut:
            return unsupported(copy("preflight.focusUnavailable", "Dieser Fokus-Handoff kann nicht sicher geprüft oder wiederhergestellt werden."))
        }
        return ready(step.explanation)
    }

    func mappedDisplays(_ values: [String: String]) -> [(DimmableDisplay, String)] {
        dimmingStore.displays.compactMap { display in
            let value = DisplayScalingStore.profileKeys(for: display).compactMap { values[$0] }.first
            return value.map { (display, $0) }
        }
    }

    func mappedBrightnessDisplays(_ values: [String: Double]) -> [(DimmableDisplay, Double)] {
        dimmingStore.displays.compactMap { display in
            let value = DisplayScalingStore.profileKeys(for: display).compactMap { values[$0] }.first
            return value.map { (display, $0) }
        }
    }

    func scalingRestoreValues(
        for targets: [(DimmableDisplay, String)]
    ) -> [String: String] {
        var result: [String: String] = [:]
        for (display, _) in targets {
            let previous = DisplayScalingStore.profileKeys(for: display)
                .compactMap { undoSnapshot?.scalingOptionIDByDisplayID[$0] }
                .first ?? scalingStore.currentOption(for: display)?.id
            if let previous {
                let key = WorkspaceProfileStore.displayKey(for: display)
                result[key] = previous
                undoSnapshot?.scalingOptionIDByDisplayID[key] = previous
            }
        }
        return result
    }

    func brightnessRestoreValues(
        for targets: [(DimmableDisplay, Double)]
    ) -> [String: Double] {
        var result: [String: Double] = [:]
        for (display, _) in targets {
            let previous = DisplayScalingStore.profileKeys(for: display)
                .compactMap { undoSnapshot?.brightnessByDisplayID[$0] }
                .first ?? dimmingStore.brightness(for: display.id)
            let key = WorkspaceProfileStore.displayKey(for: display)
            result[key] = previous
            undoSnapshot?.brightnessByDisplayID[key] = previous
        }
        return result
    }

    func resolvedPowerTargets(
        _ values: [String: DisplayPowerCommandState]
    ) -> [(id: String, state: DisplayPowerCommandState, display: DimmableDisplay?)] {
        inputSwitchStore.powerTargets(from: values, displays: dimmingStore.displays).map { target in
            let display: DimmableDisplay?
            if case .display(let value) = target.kind { display = value } else { display = nil }
            return (target.id, target.state, display)
        }
    }

    func inputCapabilityIsConfirmed(_ device: DisplayInputDevice) -> Bool {
        switch device.backend {
        case .webOS:
            return inputSwitchStore.lgTrustState == .bound
        case .ddcCI:
            guard let displayID = device.runtimeDisplayID,
                  let display = dimmingStore.displays.first(where: { $0.id == displayID })
            else { return false }
            return dimmingStore.hardwareStore.controlState(.inputSource, for: display)?.isWritable == true
        }
    }

    func powerCapabilityIsConfirmed(
        _ target: (id: String, state: DisplayPowerCommandState, display: DimmableDisplay?)
    ) -> Bool {
        guard target.state != .unknown else { return false }
        guard let display = target.display else {
            if target.id != InputSwitchStore.lgPowerStateID { return false }
            if target.state == .on {
                return !inputSwitchStore.lgMACAddress.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            }
            return inputSwitchStore.lgTrustState == .bound
        }
        if DisplayIdentity.knownIdentity(for: display) == .lg {
            if target.state == .on {
                return !inputSwitchStore.lgMACAddress.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            }
            return inputSwitchStore.lgTrustState == .bound
        }
        return dimmingStore.hardwareStore.controlState(.powerMode, for: display)?.isWritable == true
    }

    func ready(_ explanation: String, diagnostics: [String] = []) -> WorkspaceScenePreflightDecision {
        .ready(explanation, diagnostics: diagnostics)
    }

    func unsupported(_ explanation: String) -> WorkspaceScenePreflightDecision {
        .unsupported(explanation, diagnostics: ["preflight=unsupported"])
    }

    func denied(_ explanation: String, diagnostics: [String] = ["preflight=denied"]) -> WorkspaceScenePreflightDecision {
        .denied(explanation, diagnostics: diagnostics)
    }

    func copy(_ suffix: String, _ fallback: String) -> String {
        L10n.string("workspace.scene.\(suffix)", fallback)
    }
}
