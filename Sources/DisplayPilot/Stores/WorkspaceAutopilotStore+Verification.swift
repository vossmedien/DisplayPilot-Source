import Foundation

extension WorkspaceAutopilotStore {
    func verify(_ step: WorkspaceAutopilotStep) async -> WorkspaceSceneVerification {
        switch step.operation {
        case .displayPreset(let id):
            return verifyDisplayPreset(id)
        case .inputRoute(let id):
            return await verifyInputRoute(id)
        case .scaling(let values):
            let targets = mappedDisplays(values)
            let matches = targets.filter { scalingStore.currentOption(for: $0.0)?.id == $0.1 }.count
            return exactVerification(matches: matches, total: targets.count, label: copy("verify.scalingLabel", "Skalierungsziele"))
        case .brightness(let values):
            let targets = mappedBrightnessDisplays(values)
            let matches = targets.filter { abs(dimmingStore.brightness(for: $0.0.id) - $0.1) <= 0.03 }.count
            let hardware = targets.filter { dimmingStore.usesHardwareBrightness(for: $0.0.id) }.count
            let explanation = hardware == targets.count
                ? copy("verify.brightnessHardware", "Alle Helligkeitsziele wurden über Hardware bestätigt.")
                : copy("verify.brightnessFallback", "Alle Helligkeitsziele wurden bestätigt; mindestens ein Display nutzt sichtbar den Software-Fallback.")
            return matches == targets.count && !targets.isEmpty
                ? .verified(explanation, diagnostics: ["verified=\(matches)", "hardware=\(hardware)"])
                : .mismatch(copy("verify.brightnessMismatch", "Mindestens ein Helligkeitsziel weicht ab."), diagnostics: ["verified=\(matches)", "expected=\(targets.count)"])
        case .power(let values):
            let targets = powerTargetStatesByStepID[step.id] ?? Dictionary(
                uniqueKeysWithValues: resolvedPowerTargets(values).map { ($0.id, $0.state) }
            )
            let current = inputSwitchStore.powerStateByTargetID
            let matches = targets.filter { current[$0.key] == $0.value }.count
            guard matches == targets.count, !targets.isEmpty else {
                return .mismatch(
                    copy("verify.powerMismatch", "Mindestens ein Monitor-Strombefehl wurde nicht bestätigt."),
                    diagnostics: ["acknowledged=\(matches)", "expected=\(targets.count)"]
                )
            }
            return .unverifiable(
                copy("verify.powerUnverifiable", "Die Strombefehle wurden angenommen; der physische Zustand ist nicht unabhängig lesbar."),
                diagnostics: ["acknowledged=\(matches)", "physicalReadback=unavailable"]
            )
        case .launch(let item):
            return verifyLaunch(item)
        case .windowLayout(let id):
            return verifyWindowLayout(id)
        case .windowSwitcher(let scope):
            let matches = WorkspaceWindowSwitcherScope(settings: windowSwitcherStore.settings) == scope
            return booleanVerification(matches, success: copy("verify.switcherSuccess", "Fensterwechsler-Filter wurden bestätigt."), failure: copy("verify.switcherMismatch", "Fensterwechsler-Filter weichen ab."))
        case .menuBar(let configuration):
            return booleanVerification(
                menuBarControlStore.configuration == configuration.normalized(),
                success: copy("verify.menuBarSuccess", "Die Menüleisten-Konfiguration wurde bestätigt."),
                failure: copy("verify.menuBarMismatch", "Die Menüleisten-Konfiguration weicht ab.")
            )
        case .clipboardRules(let rules):
            return booleanVerification(
                settingsStore.settings.clipboard.appRules == ClipboardSettings.normalizedRules(rules),
                success: copy("verify.clipboardSuccess", "Die lokalen Clipboard-Regeln wurden bestätigt."),
                failure: copy("verify.clipboardMismatch", "Die Clipboard-Regeln weichen ab.")
            )
        case .presentation(let preference, _):
            let isActive = privacyGuardStore.settings.presentation.isActive()
            let matches = preference == .activate ? isActive : !isActive
            return booleanVerification(matches, success: copy("verify.privacySuccess", "Der Privacy-Zustand wurde bestätigt."), failure: copy("verify.privacyMismatch", "Der Privacy-Zustand weicht ab."))
        case .alwaysAwake(let expected):
            return booleanVerification(alwaysAwakeStore.isEnabled == expected, success: copy("verify.awakeSuccess", "Der Wachhalte-Zustand wurde bestätigt."), failure: copy("verify.awakeMismatch", "Der Wachhalte-Zustand weicht ab."))
        case .appAction(let action):
            return await verifyApplicationAction(action)
        case .automationRules(let ids):
            return booleanVerification(automationClient.areRulesEnabled(ids), success: copy("verify.automationSuccess", "Die ausgewählten Automationen sind aktiv."), failure: copy("verify.automationMismatch", "Mindestens eine ausgewählte Automation ist nicht aktiv."))
        case .appVolumes(let commands):
            return booleanVerification(
                AppVolumeStore.shared.map { store in commands.allSatisfy(store.reflects) } == true,
                success: copy("verify.appVolumeSuccess", "Die App-Lautstärken wurden bestätigt."),
                failure: copy("verify.appVolumeMismatch", "Mindestens eine App-Lautstärke weicht ab.")
            )
        case .audioOutput, .focusShortcut:
            return .unverifiable(copy("verify.unavailable", "Diese Systemfunktion bietet keinen sicheren Zustandsnachweis."), diagnostics: ["verification=unavailable"])
        }
    }

    func verifyDisplayPreset(_ id: String) -> WorkspaceSceneVerification {
        guard let preset = DisplayPreset.preset(withID: id) else {
            return .mismatch(copy("verify.displayMissing", "Das Display-Layout fehlt."), diagnostics: ["verification=missingPreset"])
        }
        let matches: Bool
        switch preset.kind {
        case .displaySet(let selection):
            matches = displayStore.snapshot.activeExternalDisplayKeys == selection.activeDisplayKeys
        case .workspace(.all):
            matches = displayStore.snapshot.isAllConnectedDisplaysExtended
        case .workspace(let scope):
            matches = displayStore.snapshot.state.workspaceScope == scope
        }
        return booleanVerification(matches, success: copy("verify.displaySuccess", "Die sichtbare Display-Topologie wurde bestätigt."), failure: copy("verify.displayMismatch", "Die sichtbare Display-Topologie weicht vom Plan ab."))
    }

    func verifyInputRoute(_ id: String) async -> WorkspaceSceneVerification {
        guard let route = inputSwitchStore.routingProfile(withID: id) else {
            return .mismatch(copy("verify.inputMissing", "Die Eingangsroute fehlt."), diagnostics: ["verification=missingRoute"])
        }
        let devices = inputSwitchStore.connectedDevices(for: dimmingStore.displays)
        let plan = inputSwitchStore.routePlan(for: route, devices: devices)
        let currentInputs: [String: String]
        do {
            currentInputs = try await confirmedCurrentInputs(devices: devices)
        } catch {
            return .unverifiable(
                copy("verify.inputUnverifiable", "Die Monitor-Eingänge konnten nach dem Schalten nicht vollständig gelesen werden."),
                diagnostics: ["verificationError=\(PrivacyRedactor.redactSensitiveText(error.localizedDescription))"]
            )
        }
        let matches = plan.steps.filter { step in
            step.sourceID != nil && currentInputs[step.deviceID] == step.sourceID
        }.count
        return exactVerification(matches: matches, total: plan.steps.count, label: copy("verify.inputLabel", "Monitor-Eingänge"))
    }

    func verifyLaunch(_ item: WorkspaceLaunchItem) -> WorkspaceSceneVerification {
        let identifier = applicationIdentifier(for: item)
        guard let identifier else {
            return .unverifiable(
                copy("verify.launchUnverifiable", "macOS bestätigt das Öffnen dieses Ziels nicht mit einem dauerhaft prüfbaren Zustand."),
                diagnostics: ["verification=handoffOnly"]
            )
        }
        let running: Bool
        if case .running = applicationService.state(bundleIdentifier: identifier) { running = true } else { running = false }
        return booleanVerification(running, success: copy("verify.launchSuccess", "Die Ziel-App läuft."), failure: copy("verify.launchMismatch", "Die Ziel-App läuft nach dem Öffnen nicht."))
    }

    func verifyWindowLayout(_ id: String) -> WorkspaceSceneVerification {
        guard let target = windowLayoutStore.snapshot(withID: id) else {
            return .mismatch(copy("verify.windowMissing", "Das Fensterlayout fehlt."), diagnostics: ["verification=missingSnapshot"])
        }
        do {
            let actual = try windowRecoveryService.captureLayout(named: "DisplayPilot Verify")
            let result = WorkspaceSceneWindowLayoutVerifier.verify(target: target, actual: actual)
            let diagnostics = ["matched=\(result.matched)", "missing=\(result.missing)", "misplaced=\(result.misplaced)"]
            return result.isVerified
                ? .verified(copy("verify.windowSuccess", "Das Fensterlayout wurde ohne Inhaltsdaten bestätigt."), diagnostics: diagnostics)
                : .mismatch(copy("verify.windowMismatch", "Mindestens ein Fenster fehlt oder weicht von seiner Zielposition ab."), diagnostics: diagnostics)
        } catch {
            return .unverifiable(copy("verify.windowUnverifiable", "Das Fensterlayout konnte nach dem Anwenden nicht erneut geprüft werden."), diagnostics: [
                "verificationError=\(PrivacyRedactor.redactSensitiveText(error.localizedDescription))"
            ])
        }
    }
}
