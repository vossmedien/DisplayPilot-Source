import SwiftUI

extension InputRoutingSettingsSection {
    var readbackActions: some View {
        HStack(spacing: 8) {
            Button {
                inputSwitchStore.refreshCurrentInputs(devices: connectedInputDevices)
            } label: {
                if inputSwitchStore.isReadingInputs {
                    ProgressView()
                        .controlSize(.small)
                } else {
                    Label(L10n.string("input.current.read.button", "Aktuelle Inputs lesen"), systemImage: "eye")
                        .frame(minWidth: 140, alignment: .leading)
                }
            }
            .buttonStyle(.glass)
            .disabled(inputSwitchStore.isWorking || inputSwitchStore.isReadingInputs || connectedInputDevices.isEmpty)

            Button {
                inputSwitchStore.persistDefaultSourceIDs(for: connectedInputDevices)
            } label: {
                Label(L10n.string("input.profile.defaults.save", "Setup vorbereiten"), systemImage: "wand.and.stars")
                    .frame(minWidth: 126, alignment: .leading)
            }
            .buttonStyle(.glass)
            .disabled(
                inputSwitchStore.isWorking ||
                inputSwitchStore.isReadingInputs ||
                connectedInputDevices.isEmpty ||
                !inputSwitchStore.hasInferredSourceIDs(for: connectedInputDevices)
            )
            .help(L10n.string(
                "input.profile.defaults.save.help",
                "Speichert vorgeschlagene Standard-Inputs für neu erkannte Monitore, damit Profile sofort unterschiedlich schalten."
            ))

            Button {
                inputSwitchStore.addStandardDeviceProfiles()
            } label: {
                Label(L10n.string("input.profile.standard.add", "Standardgeräte"), systemImage: "person.2.badge.gearshape")
                    .frame(minWidth: 126, alignment: .leading)
            }
            .buttonStyle(.glass)
            .disabled(inputSwitchStore.isWorking || inputSwitchStore.isReadingInputs)
            .help(L10n.string(
                "input.profile.standard.add.help",
                "Legt fehlende Profile für zweiten Mac, Gaming-PC und Konsole mit unterschiedlichen Standard-Inputs an."
            ))

            Spacer()
        }
    }

    @ViewBuilder
    var statusMessages: some View {
        if inputSwitchStore.needsLGPairingRepair {
            HStack(alignment: .top, spacing: 8) {
                StatusMessageView(
                    message: L10n.string(
                        "input.lg.permissionRepair",
                        "LG webOS hat die Berechtigung verweigert. Starte das Pairing neu und bestätige die Anfrage am TV."
                    ),
                    style: .warning
                )

                Button {
                    inputSwitchStore.repairLGPairing()
                } label: {
                    Label(L10n.string("input.lg.repairPairing", "Pairing reparieren"), systemImage: "link.badge.plus")
                }
                .buttonStyle(.glass)
                .disabled(inputSwitchStore.isWorking)
            }
        }

        if inputSwitchStore.usesIdenticalRoutingProfiles(for: connectedInputDevices) {
            StatusMessageView(
                message: L10n.string(
                    "input.profile.identical",
                    "Beide Computer-Profile verwenden dieselben Inputs. Ändere die Zuordnung in den Einstellungen, damit der Umschaltbutton eine sichtbare Wirkung hat."
                ),
                style: .warning,
                showsCopyButton: false
            )
        }

        if let message = inputSwitchStore.lastMessage {
            Text(message)
                .font(.caption)
                .foregroundStyle(.secondary)
        }

        if let error = inputSwitchStore.lastError {
            StatusMessageView(message: error, style: .error)
        }
    }
}
