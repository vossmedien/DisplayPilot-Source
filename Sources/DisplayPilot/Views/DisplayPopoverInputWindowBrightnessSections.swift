import Foundation
import SwiftUI

extension DisplayPopoverView {
    var inputSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            VStack(alignment: .leading, spacing: 7) {
                LazyVGrid(columns: inputProfileColumns, spacing: 6) {
                    ForEach(quickInputProfiles) { profile in
                        Button {
                            inputSwitchStore.switchAll(to: profile, devices: connectedInputDevices)
                        } label: {
                            Label(profile.title(localDeviceName: inputSwitchStore.localDeviceName), systemImage: profile.symbolName)
                                .lineLimit(1)
                                .minimumScaleFactor(0.75)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .buttonStyle(.glass)
                        .disabled(inputSwitchStore.isWorking || connectedInputDevices.isEmpty)
                        .help(
                            L10n.format(
                                "input.profile.switchAll.help",
                                "Alle Monitore auf %@ schalten: %@",
                                profile.title(localDeviceName: inputSwitchStore.localDeviceName),
                                inputSwitchStore.profileSummary(
                                    profile,
                                    devices: connectedInputDevices,
                                    displayName: displayNameStore.displayName(for:)
                                )
                            )
                        )
                    }
                }

                Button {
                    inputSwitchStore.rememberCurrentInputsForLocalDevice(devices: connectedInputDevices)
                } label: {
                    if inputSwitchStore.isReadingInputs {
                        ProgressView()
                            .controlSize(.small)
                    } else {
                        Label(L10n.string("input.profile.rememberCurrent", "Aktuelle Inputs übernehmen"), systemImage: "checkmark.circle")
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                .buttonStyle(.glass)
                .disabled(inputSwitchStore.isWorking || inputSwitchStore.isReadingInputs || connectedInputDevices.isEmpty)

                if connectedInputDevices.isEmpty {
                    Text(L10n.string(
                        "input.profile.noConnectedDisplays.detail",
                        "Es ist aktuell kein angeschlossener Monitor mit Input-Steuerung verfügbar."
                    ))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                }

                if isFeatureEnabled(.localNetworkControl), inputSwitchStore.needsLGPairingRepair {
                    HStack(spacing: 8) {
                        StatusMessageView(
                            message: L10n.string(
                                "input.lg.permissionRepair",
                                "LG webOS hat die Berechtigung verweigert. Starte das Pairing neu und bestätige die Anfrage am TV."
                            ),
                            style: .warning,
                            showsCopyButton: false
                        )

                        Button {
                            inputSwitchStore.repairLGPairing()
                        } label: {
                            Image(systemName: "link.badge.plus")
                        }
                        .buttonStyle(.glass)
                        .disabled(inputSwitchStore.isWorking)
                        .help(L10n.string("input.lg.repairPairing", "Pairing reparieren"))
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
            }

            HStack {
                Spacer()

                if inputSwitchStore.isWorking {
                    ProgressView()
                        .controlSize(.small)
                }
            }

            VStack(spacing: 8) {
                ForEach(connectedInputDevices) { device in
                    InputDeviceRow(
                        device: device,
                        displayName: displayNameStore.displayName(for: device.display),
                        isWorking: inputSwitchStore.isWorking,
                        workingSourceID: inputSwitchStore.workingSourceID,
                        currentSourceID: inputSwitchStore.currentSourceIDByDeviceID[device.id],
                        onSelect: { source in
                            inputSwitchStore.switchInput(source, on: device)
                        }
                    )
                }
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

    var connectedInputDevices: [DisplayInputDevice] {
        let devices = inputSwitchStore.connectedDevices(for: dimmingStore.displays)
        guard !isFeatureEnabled(.localNetworkControl) else { return devices }
        return devices.filter { $0.backend != .webOS }
    }

    var quickInputProfiles: [InputRoutingProfile] {
        inputSwitchStore.routingProfiles.filter(\.isQuickSwitchCandidate)
    }

    var inputProfileColumns: [GridItem] {
        [
            GridItem(.flexible(), spacing: 6),
            GridItem(.flexible(), spacing: 6)
        ]
    }

    var actionSection: some View {
        WindowControlsPopoverSection(
            windowRecoveryStore: windowRecoveryStore,
            windowLayoutStore: windowLayoutStore,
            targetDisplayID: targetDisplayID,
            displaySnapshot: { store.snapshot },
            displayName: windowDisplayName,
            onOpenWindowSettings: onOpenWindowSettings
        )
    }

    func windowDisplayName(for connection: DisplayConnection) -> String {
        if let display = dimmingStore.displays.first(where: { $0.id == connection.displayID }) {
            return displayNameStore.displayName(for: display)
        }

        if let persistentID = connection.persistentID,
           let identity = DisplayIdentity.identity(forPersistentID: persistentID) {
            return displayNameStore.displayName(for: identity)
        }

        if connection.isBuiltIn {
            return displayNameStore.displayName(for: .builtIn)
        }

        return L10n.format("display.genericName", "Display %d", connection.displayID)
    }
}
