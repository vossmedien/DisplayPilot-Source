import SwiftUI

extension AutomationSettingsSection {
    func triggerEditor(_ rule: AutomationRule) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(L10n.string("automation.trigger", "Trigger"))
                .font(.caption.weight(.semibold))

            ViewThatFits(in: .horizontal) {
                HStack(spacing: 10) {
                    triggerKindPicker(rule)
                    triggerValueEditor(rule.trigger)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(minWidth: 420, maxWidth: .infinity, alignment: .leading)

                VStack(alignment: .leading, spacing: 8) {
                    triggerKindPicker(rule)
                    triggerValueEditor(rule.trigger)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    @ViewBuilder
    func triggerValueEditor(_ trigger: AutomationTrigger) -> some View {
        switch trigger {
        case .shortcut(let shortcut):
            HotKeyRecorder(
                shortcut: Binding(
                    get: { shortcut },
                    set: { newShortcut in automationStore.updateSelectedRule { $0.trigger = .shortcut(newShortcut) } }
                )
            )
            .frame(width: 150, height: 30)
        case .hotKey(let action):
            Picker(
                L10n.string("automation.trigger.hotKeyAction", "App-Hotkey"),
                selection: Binding(
                    get: { action },
                    set: { value in automationStore.updateSelectedRule { $0.trigger = .hotKey(value) } }
                )
            ) {
                ForEach(HotKeyAction.allCases) { hotKeyAction in
                    Text(hotKeyAction.title).tag(hotKeyAction)
                }
            }
            .labelsHidden()
            .pickerStyle(.menu)
        case .appFocused(let bundleID):
            TextField(
                "com.apple.Safari",
                text: Binding(
                    get: { bundleID },
                    set: { value in automationStore.updateSelectedRule { $0.trigger = .appFocused(bundleIdentifier: value) } }
                )
            )
            .textFieldStyle(.roundedBorder)
        case .dockingChanged(let state):
            Picker("", selection: Binding(
                get: { state },
                set: { value in automationStore.updateSelectedRule { $0.trigger = .dockingChanged(state: value) } }
            )) {
                Text(L10n.string("automation.trigger.docked", "Monitor verbunden")).tag(AutomationDockingState.docked)
                Text(L10n.string("automation.trigger.undocked", "Monitor getrennt")).tag(AutomationDockingState.undocked)
            }
            .labelsHidden().pickerStyle(.menu)
        case .networkSSID(let ssid):
            TextField("SSID", text: Binding(
                get: { ssid },
                set: { value in automationStore.updateSelectedRule { $0.trigger = .networkSSID(value) } }
            ))
            .textFieldStyle(.roundedBorder)
        case .powerSource(let source):
            Picker("", selection: Binding(
                get: { source },
                set: { value in automationStore.updateSelectedRule { $0.trigger = .powerSource(value) } }
            )) {
                Text(L10n.string("automation.trigger.externalPower", "Netzteil verbunden")).tag(AutomationPowerSource.externalPower)
                Text(L10n.string("automation.trigger.battery", "Batteriebetrieb")).tag(AutomationPowerSource.battery)
            }
            .labelsHidden().pickerStyle(.menu)
        case .batteryLevel(let threshold, let direction, let hysteresis):
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) {
                    batteryDirectionPicker(threshold: threshold, direction: direction, hysteresis: hysteresis)
                    batteryThresholdStepper(threshold: threshold, direction: direction, hysteresis: hysteresis)
                    batteryHysteresisStepper(threshold: threshold, direction: direction, hysteresis: hysteresis)
                }
                VStack(alignment: .leading, spacing: 8) {
                    batteryDirectionPicker(threshold: threshold, direction: direction, hysteresis: hysteresis)
                    batteryThresholdStepper(threshold: threshold, direction: direction, hysteresis: hysteresis)
                    batteryHysteresisStepper(threshold: threshold, direction: direction, hysteresis: hysteresis)
                }
            }
        case .thermalState(let threshold):
            Picker("", selection: Binding(
                get: { threshold },
                set: { value in automationStore.updateSelectedRule { $0.trigger = .thermalState(atLeast: value) } }
            )) {
                ForEach(SystemThermalSeverity.allCases) { level in
                    Text(level.localizedTitle).tag(level)
                }
            }
            .labelsHidden().pickerStyle(.menu)
        case .memoryPressure(let threshold):
            Picker("", selection: Binding(
                get: { threshold },
                set: { value in automationStore.updateSelectedRule { $0.trigger = .memoryPressure(atLeast: value) } }
            )) {
                ForEach(SystemMemoryPressureLevel.allCases) { level in
                    Text(level.localizedTitle).tag(level)
                }
            }
            .labelsHidden().pickerStyle(.menu)
        case .freeStorageBelow(let gigabytes, let hysteresis):
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 10) {
                    freeStorageThresholdStepper(gigabytes: gigabytes, hysteresis: hysteresis)
                    freeStorageHysteresisStepper(gigabytes: gigabytes, hysteresis: hysteresis)
                }
                VStack(alignment: .leading, spacing: 8) {
                    freeStorageThresholdStepper(gigabytes: gigabytes, hysteresis: hysteresis)
                    freeStorageHysteresisStepper(gigabytes: gigabytes, hysteresis: hysteresis)
                }
            }
        case .networkAvailability(let isAvailable):
            Picker("", selection: Binding(
                get: { isAvailable },
                set: { value in automationStore.updateSelectedRule { $0.trigger = .networkAvailability(isAvailable: value) } }
            )) {
                Text(L10n.string("automation.trigger.networkAvailable", "Netzwerk verfügbar")).tag(true)
                Text(L10n.string("automation.trigger.networkUnavailable", "Netzwerk nicht verfügbar")).tag(false)
            }
            .labelsHidden().pickerStyle(.menu)
        case .schedule(let schedule):
            scheduleEditor(schedule)
        case .windowFocused(let bundleIdentifier):
            TextField(
                L10n.string("automation.trigger.windowFocused.placeholder", "Alle Fenster oder Bundle-ID"),
                text: Binding(
                    get: { bundleIdentifier ?? "" },
                    set: { value in
                        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
                        automationStore.updateSelectedRule {
                            $0.trigger = .windowFocused(bundleIdentifier: trimmed.isEmpty ? nil : trimmed)
                        }
                    }
                )
            )
            .textFieldStyle(.roundedBorder)
        case .windowSwitcherSelection(let bundleIdentifier):
            TextField(
                L10n.string("automation.trigger.windowSwitcherSelection.placeholder", "Alle Apps oder Bundle-ID"),
                text: Binding(
                    get: { bundleIdentifier ?? "" },
                    set: { value in
                        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
                        automationStore.updateSelectedRule {
                            $0.trigger = .windowSwitcherSelection(bundleIdentifier: trimmed.isEmpty ? nil : trimmed)
                        }
                    }
                )
            )
            .textFieldStyle(.roundedBorder)
        case .workspaceProfileChanged(let profileID):
            Picker(
                L10n.string("automation.trigger.workspaceProfileChanged", "Profil gewechselt"),
                selection: Binding(
                    get: { profileID },
                    set: { value in automationStore.updateSelectedRule { $0.trigger = .workspaceProfileChanged(profileID: value) } }
                )
            ) {
                ForEach(workspaceProfileStore.profiles) { profile in
                    Text(profile.name).tag(profile.id)
                }
                if !profileID.isEmpty,
                   !workspaceProfileStore.profiles.contains(where: { $0.id == profileID }) {
                    Text(L10n.format(
                        "automation.workspace.savedProfile",
                        "Gespeicherter Workspace: %@",
                        profileID
                    ))
                    .tag(profileID)
                }
                if workspaceProfileStore.profiles.isEmpty, profileID.isEmpty {
                    Text(L10n.string("automation.workspace.empty", "Noch kein Workspace verfügbar."))
                        .tag("")
                }
            }
            .labelsHidden()
            .pickerStyle(.menu)
        case .clipboardCaptured(let kind, let sourceBundleIdentifier):
            HStack(spacing: 8) {
                Picker(
                    L10n.string("automation.trigger.clipboard.kind", "Inhaltstyp"),
                    selection: Binding(
                        get: { kind },
                        set: { value in
                            automationStore.updateSelectedRule {
                                $0.trigger = .clipboardCaptured(
                                    kind: value,
                                    sourceBundleIdentifier: sourceBundleIdentifier
                                )
                            }
                        }
                    )
                ) {
                    Text(L10n.string("common.all", "Alle")).tag(nil as ClipboardItemKind?)
                    ForEach(ClipboardItemKind.allCases, id: \.self) { itemKind in
                        Text(itemKind.localizedTitle).tag(itemKind as ClipboardItemKind?)
                    }
                }
                .labelsHidden()
                .pickerStyle(.menu)

                TextField(
                    L10n.string("automation.trigger.clipboard.appPlaceholder", "Alle Apps oder Bundle-ID"),
                    text: Binding(
                        get: { sourceBundleIdentifier ?? "" },
                        set: { value in
                            let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
                            automationStore.updateSelectedRule {
                                $0.trigger = .clipboardCaptured(
                                    kind: kind,
                                    sourceBundleIdentifier: trimmed.isEmpty ? nil : trimmed
                                )
                            }
                        }
                    )
                )
                .textFieldStyle(.roundedBorder)
            }
        case .displaySetChanged, .wakeOrUnlock, .cursorDisplayChanged:
            Text(trigger.title)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private func batteryDirectionPicker(
        threshold: Double,
        direction: AutomationThresholdDirection,
        hysteresis: Double
    ) -> some View {
        Picker("", selection: Binding(
            get: { direction },
            set: { value in
                automationStore.updateSelectedRule {
                    $0.trigger = .batteryLevel(
                        thresholdPercent: threshold,
                        direction: value,
                        hysteresisPercent: hysteresis
                    )
                }
            }
        )) {
            Text(L10n.string("automation.threshold.below", "unter")).tag(AutomationThresholdDirection.below)
            Text(L10n.string("automation.threshold.above", "über")).tag(AutomationThresholdDirection.above)
        }
        .labelsHidden()
        .pickerStyle(.menu)
    }

    private func batteryThresholdStepper(
        threshold: Double,
        direction: AutomationThresholdDirection,
        hysteresis: Double
    ) -> some View {
        Stepper(value: Binding(
            get: { threshold },
            set: { value in
                automationStore.updateSelectedRule {
                    $0.trigger = .batteryLevel(
                        thresholdPercent: value,
                        direction: direction,
                        hysteresisPercent: hysteresis
                    )
                }
            }
        ), in: 5...95, step: 5) {
            Text("\(threshold, specifier: "%.0f") %").monospacedDigit()
        }
    }

    private func batteryHysteresisStepper(
        threshold: Double,
        direction: AutomationThresholdDirection,
        hysteresis: Double
    ) -> some View {
        Stepper(value: Binding(
            get: { hysteresis },
            set: { value in
                automationStore.updateSelectedRule {
                    $0.trigger = .batteryLevel(
                        thresholdPercent: threshold,
                        direction: direction,
                        hysteresisPercent: value
                    )
                }
            }
        ), in: 1...20, step: 1) {
            Text(L10n.format("automation.hysteresis.value", "Hysterese %.0f %%", hysteresis))
                .monospacedDigit()
        }
    }

    private func freeStorageThresholdStepper(gigabytes: Double, hysteresis: Double) -> some View {
        Stepper(value: Binding(
            get: { gigabytes },
            set: { value in
                automationStore.updateSelectedRule {
                    $0.trigger = .freeStorageBelow(gigabytes: value, hysteresisGigabytes: hysteresis)
                }
            }
        ), in: 1...1_000, step: 5) {
            Text("< \(gigabytes, specifier: "%.0f") GB").monospacedDigit()
        }
    }

    private func freeStorageHysteresisStepper(gigabytes: Double, hysteresis: Double) -> some View {
        Stepper(value: Binding(
            get: { hysteresis },
            set: { value in
                automationStore.updateSelectedRule {
                    $0.trigger = .freeStorageBelow(gigabytes: gigabytes, hysteresisGigabytes: value)
                }
            }
        ), in: 1...100, step: 1) {
            Text(L10n.format("automation.hysteresis.storage", "Hysterese %.0f GB", hysteresis))
                .monospacedDigit()
        }
    }

    private func scheduleEditor(_ schedule: AutomationSchedule) -> some View {
        HStack(spacing: 8) {
            Picker("", selection: Binding(
                get: { schedule.dayGroup },
                set: { value in updateSchedule(schedule) { $0.dayGroup = value } }
            )) {
                Text(L10n.string("automation.schedule.everyDay", "Täglich")).tag(AutomationScheduleDayGroup.everyDay)
                Text(L10n.string("automation.schedule.weekdays", "Mo–Fr")).tag(AutomationScheduleDayGroup.weekdays)
                Text(L10n.string("automation.schedule.weekends", "Sa–So")).tag(AutomationScheduleDayGroup.weekends)
            }
            Picker("", selection: Binding(
                get: { schedule.hour },
                set: { value in updateSchedule(schedule) { $0.hour = value } }
            )) { ForEach(0..<24, id: \.self) { Text(String(format: "%02d", $0)).tag($0) } }
            Text(":")
            Picker("", selection: Binding(
                get: { schedule.minute },
                set: { value in updateSchedule(schedule) { $0.minute = value } }
            )) { ForEach(0..<60, id: \.self) { Text(String(format: "%02d", $0)).tag($0) } }
        }
        .labelsHidden().pickerStyle(.menu)
    }

    private func updateSchedule(_ schedule: AutomationSchedule, update: (inout AutomationSchedule) -> Void) {
        var next = schedule
        update(&next)
        automationStore.updateSelectedRule { $0.trigger = .schedule(next) }
    }

    func debounceEditor(_ rule: AutomationRule) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(L10n.string("automation.debounce", "Debounce"))
                    .font(.caption.weight(.semibold))
                Spacer()
                Text("\(rule.debounceMilliseconds) ms")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }

            Slider(
                value: Binding(
                    get: { Double(rule.debounceMilliseconds) },
                    set: { value in automationStore.updateSelectedRule { $0.debounceMilliseconds = Int(value.rounded()) } }
                ),
                in: 0...5_000,
                step: 250
            )
            if !rule.systemHealthDemand.isEmpty {
                HStack {
                    Text(L10n.string("automation.cooldown", "Cooldown"))
                        .font(.caption.weight(.semibold))
                    Spacer()
                    Text(L10n.format(
                        "automation.cooldown.seconds",
                        "%d s",
                        rule.cooldownMilliseconds / 1_000
                    ))
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
                }
                Slider(
                    value: Binding(
                        get: { Double(rule.cooldownMilliseconds) },
                        set: { value in
                            automationStore.updateSelectedRule { $0.cooldownMilliseconds = Int(value.rounded()) }
                        }
                    ),
                    in: 5_000...600_000,
                    step: 5_000
                )
            }
        }
    }
}
