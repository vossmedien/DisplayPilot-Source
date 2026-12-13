import AppKit
import Foundation

@MainActor
struct WorkspaceAutopilotPlanner {
    let fileManager: FileManager
    let applicationURL: (String) -> URL?

    init(
        fileManager: FileManager = .default,
        applicationURL: @escaping (String) -> URL? = { NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0) }
    ) {
        self.fileManager = fileManager
        self.applicationURL = applicationURL
    }

    func plan(
        profile: WorkspaceProfile,
        displayStore: DisplayStore,
        inputSwitchStore: InputSwitchStore,
        dimmingStore: DimmingStore,
        windowLayoutStore: WindowLayoutStore,
        availableAutomationRuleIDs: Set<String> = []
    ) -> WorkspaceAutopilotPlan {
        var steps: [WorkspaceAutopilotStep] = []
        appendDisplaySteps(
            profile,
            inputSwitchStore: inputSwitchStore,
            dimmingStore: dimmingStore,
            to: &steps
        )
        for item in profile.scene.launchItems where item.isEnabled {
            steps.append(launchStep(item))
        }
        appendExperienceSteps(
            profile,
            windowLayoutStore: windowLayoutStore,
            availableAutomationRuleIDs: availableAutomationRuleIDs,
            to: &steps
        )
        for action in profile.scene.applicationActions where action.isEnabled {
            steps.append(applicationActionStep(action))
        }
        _ = displayStore
        return WorkspaceAutopilotPlan(
            id: UUID().uuidString,
            profileID: profile.id,
            profileName: profile.name,
            createdAt: Date(),
            steps: uniquelyIdentified(steps)
        )
    }

    private func appendDisplaySteps(
        _ profile: WorkspaceProfile,
        inputSwitchStore: InputSwitchStore,
        dimmingStore: DimmingStore,
        to steps: inout [WorkspaceAutopilotStep]
    ) {
        if let id = profile.displayPresetID {
            let preset = DisplayPreset.preset(withID: id)
            steps.append(step(
                "display", L10n.string("workspace.scene.step.displays", "Displays und Topologie"),
                preset.map { L10n.format("workspace.scene.explain.displays", "Aktiviert %@ und prüft die sichtbare Display-Topologie.", $0.title) }
                    ?? L10n.string("workspace.scene.explain.displaysMissing", "Das gespeicherte Display-Layout ist nicht mehr verfügbar."),
                "display.2", .displayPreset(id), preset == nil ? .unavailable(missingCapability) : .available,
                diagnostics: ["operation=displayPreset", "presetID=\(id)"]
            ))
        }
        if let id = profile.inputRouteProfileID {
            let route = inputSwitchStore.routingProfile(withID: id)
            steps.append(step(
                "input", L10n.string("workspace.scene.step.inputs", "Monitor-Eingänge"),
                L10n.string("workspace.scene.explain.inputs", "Schaltet nur verbundene Monitore mit bestätigter Steuerungsmöglichkeit."),
                "cable.connector", .inputRoute(id),
                route != nil ? .available : .unavailable(missingCapability),
                diagnostics: ["operation=inputRoute", "routeID=\(id)"]
            ))
        }
        appendMappedDisplaySteps(profile, to: &steps)
    }

    private func appendMappedDisplaySteps(
        _ profile: WorkspaceProfile,
        to steps: inout [WorkspaceAutopilotStep]
    ) {
        if !profile.scalingOptionIDByDisplayID.isEmpty {
            let count = profile.scalingOptionIDByDisplayID.count
            steps.append(step(
                "scaling", L10n.string("workspace.scene.step.scaling", "Skalierung und Bildrate"),
                WorkspaceSceneCopy.count("workspace.scene.explain.scaling", value: count,
                                         one: "Wendet einen bestätigten Modus auf %d Display an und prüft Skalierung sowie Bildrate.",
                                         other: "Wendet bestätigte Modi auf %d Displays an und prüft Skalierung sowie Bildrate."),
                "rectangle.compress.vertical", .scaling(profile.scalingOptionIDByDisplayID),
                .available,
                diagnostics: ["operation=scaling", "targetCount=\(count)"]
            ))
        }
        if !profile.brightnessByDisplayID.isEmpty {
            let count = profile.brightnessByDisplayID.count
            steps.append(step(
                "brightness", L10n.string("workspace.scene.step.brightness", "Helligkeit"),
                WorkspaceSceneCopy.count("workspace.scene.explain.brightness", value: count,
                                         one: "Stellt %d Helligkeitsziel über Hardware oder den sichtbaren Software-Fallback ein.",
                                         other: "Stellt %d Helligkeitsziele über Hardware oder den sichtbaren Software-Fallback ein."),
                "sun.max", .brightness(profile.brightnessByDisplayID),
                .available,
                diagnostics: ["operation=brightness", "targetCount=\(count)"]
            ))
        }
        if !profile.powerStateByDisplayID.isEmpty {
            let count = profile.powerStateByDisplayID.count
            steps.append(step(
                "power", L10n.string("workspace.scene.step.power", "Monitor-Stromstatus"),
                WorkspaceSceneCopy.count("workspace.scene.explain.power", value: count,
                                         one: "Sendet %d bestätigtes Monitor-Stromziel; der physische Zustand wird separat als nicht unabhängig lesbar markiert.",
                                         other: "Sendet %d bestätigte Monitor-Stromziele; der physische Zustand wird separat als nicht unabhängig lesbar markiert."),
                "power", .power(profile.powerStateByDisplayID), .available,
                risk: .attention, diagnostics: ["operation=power", "targetCount=\(count)"]
            ))
        }
    }

    private func appendExperienceSteps(
        _ profile: WorkspaceProfile,
        windowLayoutStore: WindowLayoutStore,
        availableAutomationRuleIDs: Set<String>,
        to steps: inout [WorkspaceAutopilotStep]
    ) {
        if let id = profile.windowLayoutSnapshotID {
            let available = windowLayoutStore.snapshot(withID: id) != nil
            steps.append(step(
                "windows", L10n.string("workspace.scene.step.windows", "Fensterlayout"),
                L10n.string("workspace.scene.explain.windows", "Ordnet bekannte Fenster über die macOS-Bedienungshilfen neu an und prüft Positionen."),
                "macwindow.on.rectangle", .windowLayout(id), available ? .available : .unavailable(missingCapability),
                diagnostics: ["operation=windowLayout", "snapshotID=\(id)"]
            ))
        }
        if let scope = profile.windowSwitcherScope {
            steps.append(step("switcher", L10n.string("workspace.scene.step.switcher", "Fensterwechsler"),
                              L10n.string("workspace.scene.explain.switcher", "Übernimmt die gewählten Display-, Space- und App-Filter."),
                              "rectangle.stack", .windowSwitcher(scope), .available, diagnostics: ["operation=windowSwitcher"]))
        }
        appendModuleSteps(profile, to: &steps)
        if !profile.automationRuleIDs.isEmpty {
            let missing = Set(profile.automationRuleIDs).subtracting(availableAutomationRuleIDs)
            steps.append(step(
                "automations", L10n.string("workspace.scene.step.automations", "Ausgewählte Automationen"),
                WorkspaceSceneCopy.count("workspace.scene.explain.automations", value: profile.automationRuleIDs.count,
                                         one: "Aktiviert %d ausdrücklich ausgewählte Automation.",
                                         other: "Aktiviert %d ausdrücklich ausgewählte Automationen."),
                "bolt.badge.clock", .automationRules(profile.automationRuleIDs),
                missing.isEmpty ? .available : .unavailable(missingCapability),
                diagnostics: ["operation=automationRules", "targetCount=\(profile.automationRuleIDs.count)"]
            ))
        }
    }

    private func appendModuleSteps(_ profile: WorkspaceProfile, to steps: inout [WorkspaceAutopilotStep]) {
        let scene = profile.scene
        if let configuration = scene.menuBarConfiguration {
            steps.append(step("menubar", L10n.string("workspace.scene.step.menuBar", "Menüleisten-Modul"),
                              L10n.string("workspace.scene.explain.menuBar", "Übernimmt die gespeicherte, lokale Menüleisten-Konfiguration."),
                              "menubar.rectangle", .menuBar(configuration), .available, diagnostics: ["operation=menuBar"]))
        }
        if let rules = scene.clipboardAppRules {
            steps.append(step("clipboard", L10n.string("workspace.scene.step.clipboard", "Clipboard-Regeln"),
                              WorkspaceSceneCopy.count("workspace.scene.explain.clipboard", value: rules.count,
                                                       one: "Aktiviert %d lokale App-Regel ohne Clipboard-Inhalte zu speichern.",
                                                       other: "Aktiviert %d lokale App-Regeln ohne Clipboard-Inhalte zu speichern."),
                              "clipboard", .clipboardRules(rules), .available, diagnostics: ["operation=clipboardRules", "ruleCount=\(rules.count)"]))
        }
        if scene.presentationPreference != .unchanged {
            steps.append(step("presentation", L10n.string("workspace.scene.step.privacy", "Fokus und Privacy"),
                              L10n.format("workspace.scene.explain.privacy", "Setzt den lokalen Privacy-Zustand auf %@.", scene.presentationPreference.title),
                              "person.crop.rectangle.badge.plus", .presentation(scene.presentationPreference, scene.presentationDuration), .available,
                              diagnostics: ["operation=presentation"]))
        }
        if let value = profile.alwaysAwakeEnabled {
            steps.append(step("awake", L10n.string("workspace.scene.step.awake", "Wachhalten"),
                              value ? L10n.string("workspace.scene.explain.awakeOn", "Hält diesen Mac während der Szene wach.")
                                  : L10n.string("workspace.scene.explain.awakeOff", "Beendet das Wachhalten durch DisplayPilot."),
                              "cup.and.saucer", .alwaysAwake(value), .available, diagnostics: ["operation=alwaysAwake"]))
        }
        if let commands = scene.appVolumeCommands, !commands.isEmpty {
            steps.append(step("appVolume", L10n.string("workspace.scene.step.appVolume", "App-Lautstärken"),
                              commands.map(\.summary).joined(separator: " · "), "slider.vertical.3", .appVolumes(commands),
                              AppVolumeStore.shared?.isAvailable == true ? .available : .unavailable(missingCapability),
                              diagnostics: ["operation=appVolumes", "count=\(commands.count)"]))
        }
        appendSystemHandoffs(scene, to: &steps)
    }

    private func appendSystemHandoffs(_ scene: WorkspaceSceneSettings, to steps: inout [WorkspaceAutopilotStep]) {
        if let uid = scene.audioOutputDeviceUID {
            steps.append(step("audio", L10n.string("workspace.scene.step.audio", "Audio-Ausgabe"),
                              L10n.string("workspace.scene.audioUnavailable", "Audio bleibt unverändert, bis ein verifizierbarer Systemdienst verfügbar ist."),
                              "speaker.wave.2", .audioOutput(uid), .unavailable(missingCapability), diagnostics: ["operation=audioOutput"]))
        }
        if let name = scene.focusShortcutName {
            steps.append(step("focus", L10n.string("workspace.scene.step.focus", "Fokus-Handoff"),
                              L10n.string("workspace.scene.focusUnavailable", "Der Shortcut bleibt unverändert, weil sein Ergebnis nicht sicher verifiziert oder wiederhergestellt werden kann."),
                              "moon", .focusShortcut(name), .unavailable(missingCapability), risk: .attention,
                              diagnostics: ["operation=focusShortcut"]))
        }
    }

    func step(
        _ id: String, _ title: String, _ explanation: String, _ image: String,
        _ operation: WorkspaceAutopilotOperation, _ availability: WorkspaceAutopilotAvailability,
        risk: WorkspaceAutopilotRisk = .safe, diagnostics: [String] = []
    ) -> WorkspaceAutopilotStep {
        WorkspaceAutopilotStep(id: id, title: title, explanation: explanation, systemImage: image,
                               operation: operation, risk: risk, availability: availability,
                               diagnosticDetails: ["stepID=\(id)"] + diagnostics)
    }

    var missingCapability: String {
        L10n.string("workspace.scene.capabilityUnavailable", "Die benötigte Funktion oder das Ziel ist momentan nicht sicher verfügbar.")
    }
}
