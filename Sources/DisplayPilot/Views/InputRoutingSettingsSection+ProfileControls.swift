import SwiftUI

extension InputRoutingSettingsSection {
    var header: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(alignment: .firstTextBaseline) {
                SectionHeader(
                    title: L10n.string("settings.inputProfiles", "Input-Profile"),
                    systemImage: "arrow.triangle.2.circlepath"
                )

                Spacer()

                Button {
                    importRoutingProfiles()
                } label: {
                    Label(L10n.string("input.profile.import", "Importieren"), systemImage: "square.and.arrow.down")
                }
                .buttonStyle(.glass)
                .disabled(inputSwitchStore.isWorking || inputSwitchStore.isReadingInputs)
                .help(L10n.string("input.profile.import.help", "Input-Profile aus einer JSON-Datei importieren."))

                Button {
                    exportRoutingProfiles()
                } label: {
                    Label(L10n.string("input.profile.export", "Exportieren"), systemImage: "square.and.arrow.up")
                }
                .buttonStyle(.glass)
                .disabled(inputSwitchStore.routingProfiles.isEmpty)
                .help(L10n.string("input.profile.export.help", "Input-Profile als JSON-Datei sichern."))
            }

            Text(L10n.string(
                "settings.inputProfiles.help",
                "Lege frei benennbare Geräteprofile fest. DisplayPilot erkennt Monitor-Inputs, aber nicht automatisch, ob daran ein Mac, PC oder eine Konsole hängt."
            ))
            .font(.caption)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    var profileStrip: some View {
        ScrollView(.horizontal, showsIndicators: true) {
            HStack(alignment: .top, spacing: 8) {
                ForEach(inputSwitchStore.routingProfiles) { profile in
                    InputRoutingProfileEditor(
                        profile: profile,
                        inputSwitchStore: inputSwitchStore,
                        displayNameStore: displayNameStore,
                        connectedDevices: connectedInputDevices,
                        routePlan: inputSwitchStore.routePlan(for: profile, devices: connectedInputDevices)
                    )
                    .frame(width: profileColumnWidth)
                }

                Menu {
                    Button(L10n.string("input.profile.add.secondMac", "Zweiter Mac")) {
                        inputSwitchStore.addRoutingProfile(kind: .secondMac)
                    }
                    Button(L10n.string("input.profile.add.gamingPC", "Gaming-PC")) {
                        inputSwitchStore.addRoutingProfile(kind: .gamingPC)
                    }
                    Button(L10n.string("input.profile.add.console", "Konsole")) {
                        inputSwitchStore.addRoutingProfile(kind: .console)
                    }
                    Button(L10n.string("input.profile.add.mediaDevice", "Media Device")) {
                        inputSwitchStore.addRoutingProfile(kind: .mediaDevice)
                    }
                    Button(L10n.string("input.profile.add.custom", "Benutzerdefiniert")) {
                        inputSwitchStore.addRoutingProfile(kind: .custom)
                    }
                } label: {
                    Label(L10n.string("input.profile.add", "Profil hinzufügen"), systemImage: "plus")
                        .frame(width: profileColumnWidth - 18)
                        .frame(minHeight: 92)
                }
                .menuStyle(.button)
                .buttonStyle(.glass)
            }
            .padding(.bottom, 2)
        }
    }

    func exportRoutingProfiles() {
        guard let url = panelService.exportURL() else {
            return
        }

        inputSwitchStore.exportRoutingProfiles(to: url)
    }

    func importRoutingProfiles() {
        guard let url = panelService.importURL() else {
            return
        }

        inputSwitchStore.importRoutingProfiles(from: url)
    }
}
