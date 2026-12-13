import SwiftUI

extension WorkspaceSetupAssistantSection {
    var mainControls: some View {
        Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 8) {
            GridRow {
                Text(L10n.string("workspace.setup.name", "Name"))
                    .font(.caption.weight(.semibold))
                TextField(
                    L10n.string("workspace.name", "Profilname"),
                    text: Binding(
                        get: { workspaceName },
                        set: { newValue in
                            workspaceName = newValue
                            hasEditedName = true
                        }
                    )
                )
                .textFieldStyle(.roundedBorder)
            }

            GridRow {
                Text(L10n.string("workspace.kind", "Typ"))
                    .font(.caption.weight(.semibold))
                Picker(L10n.string("workspace.kind", "Typ"), selection: $deviceKind) {
                    ForEach(WorkspaceProfileDeviceKind.allCases) { kind in
                        Label(kind.title, systemImage: kind.defaultSymbolName).tag(kind)
                    }
                }
                .labelsHidden()
                .pickerStyle(.menu)
            }

            GridRow {
                Text(L10n.string("workspace.displayLayout", "Display-Layout"))
                    .font(.caption.weight(.semibold))
                Picker(L10n.string("workspace.displayLayout", "Display-Layout"), selection: $selectedPresetID) {
                    ForEach(visiblePresets) { preset in
                        Text(preset.title).tag(preset.id)
                    }
                }
                .labelsHidden()
                .pickerStyle(.menu)
            }
        }
    }

    var displaySummary: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack {
                Label(
                    L10n.plural(
                        "workspace.setup.connectedDisplays",
                        count: dimmingStore.displays.count,
                        zero: "Keine verbundenen Displays",
                        one: "Ein verbundenes Display",
                        other: "%d verbundene Displays"
                    ),
                    systemImage: "display.2"
                )
                .font(.caption.weight(.semibold))

                Spacer()

                if inputSwitchStore.isReadingInputs || windowLayoutStore.isWorking {
                    ProgressView()
                        .controlSize(.small)
                }
            }

            if dimmingStore.displays.isEmpty {
                Text(L10n.string(
                    "workspace.setup.noDisplays",
                    "Noch keine Displays gelesen. Aktualisiere die Einstellungen oder öffne das Popover einmal."
                ))
                .font(.caption2)
                .foregroundStyle(.secondary)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(dimmingStore.displays) { display in
                            WorkspaceSetupDisplayChip(
                                title: displayNameStore.displayName(for: display),
                                systemImage: display.isBuiltIn ? "macbook" : "display",
                                subtitle: display.isBuiltIn
                                    ? L10n.string("display.builtIn", "Intern")
                                    : inputSubtitle(for: display)
                            )
                        }
                    }
                    .padding(.bottom, 1)
                }
            }
        }
    }

    var captureOptions: some View {
        LazyVGrid(columns: optionColumns, alignment: .leading, spacing: 8) {
            Toggle(L10n.string("workspace.setup.createInputProfile", "Input-Profil anlegen"), isOn: $createsInputProfile)
                .toggleStyle(.checkbox)
                .disabled(deviceKind == .thisMac || connectedInputDevices.isEmpty)

            Toggle(L10n.string("workspace.setup.rememberInputs", "Aktuelle Inputs übernehmen"), isOn: $remembersCurrentInputs)
                .toggleStyle(.checkbox)
                .disabled(!createsInputProfile || connectedInputDevices.isEmpty)

            Toggle(L10n.string("workspace.captureLayout", "Display-Layout übernehmen"), isOn: $capturesLayout)
                .toggleStyle(.checkbox)

            Toggle(L10n.string("workspace.captureBrightness", "Helligkeit übernehmen"), isOn: $capturesBrightness)
                .toggleStyle(.checkbox)
                .disabled(dimmingStore.displays.isEmpty)

            Toggle(L10n.string("workspace.captureScaling", "Skalierung übernehmen"), isOn: $capturesScaling)
                .toggleStyle(.checkbox)
                .disabled(dimmingStore.displays.isEmpty)

            Toggle(L10n.string("workspace.capturePower", "Power übernehmen"), isOn: $capturesPower)
                .toggleStyle(.checkbox)
                .disabled(connectedInputDevices.isEmpty)

            Toggle(L10n.string("workspace.captureAlwaysAwake", "Wachhalten übernehmen"), isOn: $capturesAlwaysAwake)
                .toggleStyle(.checkbox)

            Toggle(L10n.string("workspace.captureWindows", "Fenster übernehmen"), isOn: $capturesWindows)
                .toggleStyle(.checkbox)

            Toggle(L10n.string("workspace.setup.addAutomations", "Automationsvorlagen"), isOn: $addsAutomationTemplates)
                .toggleStyle(.checkbox)

            Toggle(L10n.string("workspace.setup.applyNow", "Direkt anwenden"), isOn: $appliesAfterCreation)
                .toggleStyle(.checkbox)
        }
        .font(.caption)
    }

    var footerActions: some View {
        HStack(spacing: 8) {
            Text(connectedInputDevices.isEmpty
                ? L10n.string(
                    "workspace.setup.inputsUnavailable",
                    "Input-Zuordnung ist verfügbar, sobald externe inputfähige Monitore verbunden sind."
                )
                : inputRouteSummary)
                .font(.caption2)
                .foregroundStyle(.secondary)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)

            Spacer()

            Button {
                createWorkspace()
            } label: {
                Label(L10n.string("workspace.setup.create", "Workspace erstellen"), systemImage: "plus.circle.fill")
            }
            .buttonStyle(.glass)
            .disabled(workspaceName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
    }

    var optionColumns: [GridItem] {
        [
            GridItem(.flexible(), spacing: 8),
            GridItem(.flexible(), spacing: 8)
        ]
    }

    func inputSubtitle(for display: DimmableDisplay) -> String {
        if inputSwitchStore.connectedDevices(for: [display]).isEmpty {
            return L10n.string("input.profile.noConnectedDisplays", "Keine angeschlossenen inputfähigen Monitore")
        }

        return L10n.string("workspace.summary.inputs", "Inputs")
    }
}
