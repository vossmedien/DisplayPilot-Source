import SwiftUI

extension SettingsView {
    var displayNamesSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionHeader(title: L10n.string("settings.displayNames", "Monitor-Namen"), systemImage: "character.cursor.ibeam")

            if connectedDisplayNameDisplays.isEmpty {
                Text(L10n.string(
                    "settings.displayNames.noneConnected",
                    "Keine angeschlossenen Monitore gefunden."
                ))
                .font(.caption)
                .foregroundStyle(.secondary)
            } else {
                ForEach(connectedDisplayNameDisplays) { display in
                    HStack(spacing: 12) {
                        Label(display.name, systemImage: display.isBuiltIn ? "macbook" : "display")
                            .font(.subheadline.weight(.medium))
                            .frame(width: 150, alignment: .leading)

                        TextField(
                            display.name,
                            text: Binding(
                                get: { displayNameStore.customName(for: display) },
                                set: { displayNameStore.setCustomName($0, for: display) }
                            )
                        )
                        .textFieldStyle(.roundedBorder)
                        .help(L10n.format("settings.displayNames.key", "Display-Schlüssel: %@", DisplayConnection.key(for: display)))
                    }
                }
            }

            HStack {
                Spacer()

                Button(L10n.string("settings.resetNames", "Namen zurücksetzen")) {
                    displayNameStore.resetCustomNames(for: connectedDisplayNameDisplays)
                }
                .buttonStyle(.glass)
                .disabled(connectedDisplayNameDisplays.isEmpty)
            }
        }
        .padding(12)
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    var connectedDisplayNameDisplays: [DimmableDisplay] {
        var displayKeys = Set<String>()
        var displays: [DimmableDisplay] = []
        for display in dimmingStore.displays {
            let displayKey = DisplayConnection.key(for: display)
            guard !displayKeys.contains(displayKey) else {
                continue
            }
            displayKeys.insert(displayKey)
            displays.append(display)
        }
        return displays
    }
    var physicalPowerSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionHeader(
                title: L10n.string("settings.physicalPower", "Physische Monitor-Power"),
                systemImage: "powerplug"
            )

            if !connectedPhysicalPowerDisplays.isEmpty {
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(connectedPhysicalPowerDisplays) { display in
                        physicalPowerRow(for: display)

                        if display.id != connectedPhysicalPowerDisplays.last?.id {
                            Divider()
                        }
                    }
                }
            } else {
                Text(L10n.string(
                    "settings.physicalPower.noConnectedDisplays",
                    "Keine verbundenen DDC/CI-Monitore für physische Power-Steuerung erkannt."
                ))
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(12)
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    func physicalPowerRow(for display: DimmableDisplay) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Label(displayNameStore.displayName(for: display), systemImage: "display")
                .font(.subheadline.weight(.medium))
                .frame(width: 150, alignment: .leading)

            VStack(alignment: .leading, spacing: 8) {
                Toggle(
                    L10n.string("settings.physicalPower.experimental", "Experimentelle DDC-Power-Steuerung"),
                    isOn: Binding(
                        get: { inputSwitchStore.usesPhysicalPower(for: display) },
                        set: { inputSwitchStore.setUsesPhysicalPower($0, for: display) }
                    )
                )
                .toggleStyle(.switch)

                Picker(
                    L10n.string("settings.physicalPower.strategy", "Strategie"),
                    selection: Binding(
                        get: { inputSwitchStore.physicalPowerStrategy(for: display) },
                        set: { inputSwitchStore.setPhysicalPowerStrategy($0, for: display) }
                    )
                ) {
                    ForEach(DDCPhysicalPowerStrategy.allCases) { strategy in
                        Text(strategy.title).tag(strategy)
                    }
                }
                .pickerStyle(.segmented)
                .disabled(!inputSwitchStore.usesPhysicalPower(for: display))

                Text(inputSwitchStore.physicalPowerStrategy(for: display).detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)

                Text(L10n.string(
                    "settings.physicalPower.warning",
                    "Nur aktivieren, wenn der Monitor DDC/CI-Power zuverlässig annimmt. Der Standard bleibt macOS Aktiv/Inaktiv."
                ))
                .font(.caption)
                .foregroundStyle(.orange)
                .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    var connectedPhysicalPowerDisplays: [DimmableDisplay] {
        SettingsDisplayFilters.connectedPhysicalPowerDisplays(from: dimmingStore.displays)
    }
}
