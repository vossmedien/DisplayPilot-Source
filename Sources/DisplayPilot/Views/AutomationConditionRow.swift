import SwiftUI

struct AutomationConditionRow: View {
    let condition: AutomationCondition
    let displayTargets: [AutomationDisplayTarget]
    let workspaceProfiles: [WorkspaceProfile]
    let inputProfiles: [InputRoutingProfile]
    let inputTitle: (InputRoutingProfile) -> String
    let onChange: (AutomationCondition) -> Void
    let onRemove: () -> Void

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) {
                conditionKindPicker
                conditionValue
                    .frame(maxWidth: .infinity, alignment: .leading)
                removeButton
            }
            .frame(minWidth: 430, maxWidth: .infinity, alignment: .leading)

            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    conditionKindPicker
                    Spacer(minLength: 0)
                    removeButton
                }
                conditionValue
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(7)
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
    }

    private var conditionKindPicker: some View {
        Picker(
            L10n.string("automation.condition", "Bedingung"),
            selection: Binding(
                get: { condition.kind },
                set: { onChange(AutomationCondition.defaultCondition(for: $0)) }
            )
        ) {
            ForEach(AutomationConditionKind.editorCases(including: condition.kind)) { kind in
                Text(kind.title).tag(kind)
            }
        }
        .labelsHidden()
        .pickerStyle(.menu)
        .frame(width: 160)
    }

    private var removeButton: some View {
        Button(role: .destructive, action: onRemove) {
            Image(systemName: "minus.circle")
        }
        .buttonStyle(.glass)
    }

    @ViewBuilder
    private var conditionValue: some View {
        switch condition {
        case .displayConnected(let displayID):
            Picker(
                L10n.string("automation.condition.displayConnected", "Display verbunden"),
                selection: Binding(
                    get: { displayID },
                    set: { onChange(.displayConnected(displayID: $0)) }
                )
            ) {
                ForEach(displayTargets(including: displayID)) { target in
                    Text(target.name).tag(target.id)
                }
            }
            .labelsHidden()
            .pickerStyle(.menu)
        case .displayActive(let displayID):
            Picker(
                L10n.string("automation.condition.displayActive", "Display aktiv"),
                selection: Binding(
                    get: { displayID },
                    set: { onChange(.displayActive(displayID: $0)) }
                )
            ) {
                ForEach(displayTargets(including: displayID)) { target in
                    Text(target.name).tag(target.id)
                }
            }
            .labelsHidden()
            .pickerStyle(.menu)
        case .externalDisplayActive(let display):
            Picker(
                L10n.string("automation.condition.externalDisplayActive", "Externes Display aktiv"),
                selection: Binding(
                    get: { display },
                    set: { onChange(.externalDisplayActive($0)) }
                )
            ) {
                ForEach(ManagedExternalDisplay.allCases, id: \.self) { managedDisplay in
                    Text(managedDisplay.identity.name).tag(managedDisplay)
                }
            }
            .labelsHidden()
            .pickerStyle(.menu)
        case .workspaceScope(let scope):
            Picker(
                L10n.string("automation.condition.workspaceScope.title", "Display-Layout"),
                selection: Binding(
                    get: { scope },
                    set: { onChange(.workspaceScope($0)) }
                )
            ) {
                ForEach(DisplayWorkspaceScope.editorCases(including: scope), id: \.self) { workspaceScope in
                    Text(workspaceScope.title).tag(workspaceScope)
                }
            }
            .labelsHidden()
            .pickerStyle(.menu)
        case .cursorOnDisplay(let displayID):
            Picker(
                L10n.string("automation.condition.cursorOnDisplay", "Cursor auf Display"),
                selection: Binding(
                    get: { displayID },
                    set: { onChange(.cursorOnDisplay(displayID: $0)) }
                )
            ) {
                ForEach(displayTargets(including: displayID)) { target in
                    Text(target.name).tag(target.id)
                }
            }
            .labelsHidden()
            .pickerStyle(.menu)
        case .workspaceProfileActive(let profileID):
            Picker(
                L10n.string("automation.condition.workspaceProfileActive", "Workspace aktiv"),
                selection: Binding(
                    get: { profileID },
                    set: { onChange(.workspaceProfileActive(profileID: $0)) }
                )
            ) {
                ForEach(workspaceProfiles) { profile in
                    Text(profile.name).tag(profile.id)
                }
                if !profileID.isEmpty, !workspaceProfiles.contains(where: { $0.id == profileID }) {
                    Text(L10n.format(
                        "automation.workspace.savedProfile",
                        "Gespeicherter Workspace: %@",
                        profileID
                    ))
                    .tag(profileID)
                }
                if workspaceProfiles.isEmpty, profileID.isEmpty {
                    Text(L10n.string("automation.workspace.empty", "Noch kein Workspace verfügbar."))
                        .tag("")
                }
            }
            .labelsHidden()
            .pickerStyle(.menu)
        case .inputRouteProfileActive(let profileID):
            Picker(
                L10n.string("automation.condition.inputRouteProfileActive", "Input-Route aktiv"),
                selection: Binding(
                    get: { profileID },
                    set: { onChange(.inputRouteProfileActive(profileID: $0)) }
                )
            ) {
                ForEach(inputProfiles) { profile in
                    Text(inputTitle(profile)).tag(profile.id)
                }
                if !profileID.isEmpty, !inputProfiles.contains(where: { $0.id == profileID }) {
                    Text(L10n.format(
                        "automation.input.savedProfile",
                        "Gespeichertes Input-Profil: %@",
                        profileID
                    ))
                    .tag(profileID)
                }
                if inputProfiles.isEmpty, profileID.isEmpty {
                    Text(L10n.string("automation.input.empty", "Noch kein Input-Profil verfügbar."))
                        .tag("")
                }
            }
            .labelsHidden()
            .pickerStyle(.menu)
        case .batteryLevel(let threshold, let direction):
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) {
                    batteryDirectionPicker(threshold: threshold, direction: direction)
                    batteryThresholdStepper(threshold: threshold, direction: direction)
                }
                VStack(alignment: .leading, spacing: 8) {
                    batteryDirectionPicker(threshold: threshold, direction: direction)
                    batteryThresholdStepper(threshold: threshold, direction: direction)
                }
            }
        case .powerSource(let source):
            Picker("", selection: Binding(
                get: { source },
                set: { onChange(.powerSource($0)) }
            )) {
                Text(L10n.string("automation.trigger.externalPower", "Netzteil")).tag(AutomationPowerSource.externalPower)
                Text(L10n.string("automation.trigger.battery", "Batterie")).tag(AutomationPowerSource.battery)
            }
            .labelsHidden().pickerStyle(.menu)
        case .thermalState(let threshold):
            Picker("", selection: Binding(
                get: { threshold },
                set: { onChange(.thermalState(atLeast: $0)) }
            )) {
                ForEach(SystemThermalSeverity.allCases) { level in
                    Text(level.localizedTitle).tag(level)
                }
            }
            .labelsHidden().pickerStyle(.menu)
        case .memoryPressure(let threshold):
            Picker("", selection: Binding(
                get: { threshold },
                set: { onChange(.memoryPressure(atLeast: $0)) }
            )) {
                ForEach(SystemMemoryPressureLevel.allCases) { level in
                    Text(level.localizedTitle).tag(level)
                }
            }
            .labelsHidden().pickerStyle(.menu)
        case .freeStorageBelow(let gigabytes):
            Stepper(value: Binding(
                get: { gigabytes },
                set: { onChange(.freeStorageBelow(gigabytes: $0)) }
            ), in: 1...1_000, step: 5) {
                Text("< \(gigabytes, specifier: "%.0f") GB").monospacedDigit()
            }
        case .networkAvailability(let isAvailable):
            Picker("", selection: Binding(
                get: { isAvailable },
                set: { onChange(.networkAvailability(isAvailable: $0)) }
            )) {
                Text(L10n.string("automation.trigger.networkAvailable", "Verfügbar")).tag(true)
                Text(L10n.string("automation.trigger.networkUnavailable", "Nicht verfügbar")).tag(false)
            }
            .labelsHidden().pickerStyle(.menu)
        case .networkInterface(let interface):
            Picker("", selection: Binding(
                get: { interface },
                set: { onChange(.networkInterface($0)) }
            )) {
                ForEach(SystemNetworkInterfaceClass.allCases) { value in
                    Text(value.localizedTitle).tag(value)
                }
            }
            .labelsHidden().pickerStyle(.menu)
        }
    }

    private func batteryDirectionPicker(
        threshold: Double,
        direction: AutomationThresholdDirection
    ) -> some View {
        Picker("", selection: Binding(
            get: { direction },
            set: { onChange(.batteryLevel(thresholdPercent: threshold, direction: $0)) }
        )) {
            Text(L10n.string("automation.threshold.below", "unter")).tag(AutomationThresholdDirection.below)
            Text(L10n.string("automation.threshold.above", "über")).tag(AutomationThresholdDirection.above)
        }
        .labelsHidden()
        .pickerStyle(.menu)
    }

    private func batteryThresholdStepper(
        threshold: Double,
        direction: AutomationThresholdDirection
    ) -> some View {
        Stepper(value: Binding(
            get: { threshold },
            set: { onChange(.batteryLevel(thresholdPercent: $0, direction: direction)) }
        ), in: 5...95, step: 5) {
            Text("\(threshold, specifier: "%.0f") %")
                .monospacedDigit()
        }
    }

    private func displayTargets(including selection: String) -> [AutomationDisplayTarget] {
        guard !selection.isEmpty,
              !displayTargets.contains(where: { $0.id == selection })
        else {
            return displayTargets
        }

        return displayTargets + [
            AutomationDisplayTarget(
                id: selection,
                name: L10n.format("automation.display.savedTarget", "Gespeichertes Display: %@", selection)
            )
        ]
    }
}
