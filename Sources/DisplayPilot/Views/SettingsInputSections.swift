import SwiftUI

extension SettingsView {
    var inputSettingsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionHeader(title: "LG webOS", systemImage: "network")

            HStack(spacing: 12) {
                    Text(L10n.string("settings.host", "Host"))
                    .font(.subheadline.weight(.medium))
                    .frame(width: 86, alignment: .leading)

                TextField("192.0.2.10", text: $inputSwitchStore.lgHost)
                    .textFieldStyle(.roundedBorder)

                Button {
                    inputSwitchStore.discoverLGHost()
                } label: {
                    if inputSwitchStore.isDiscoveringLG {
                        ProgressView()
                            .controlSize(.small)
                    } else {
                        Label(L10n.string("common.search", "Suchen"), systemImage: "magnifyingglass")
                    }
                }
                .buttonStyle(.glass)
                .disabled(inputSwitchStore.isDiscoveringLG)
            }

            HStack(spacing: 12) {
                Text(L10n.string("settings.clientKey", "Client-Key"))
                    .font(.subheadline.weight(.medium))
                    .frame(width: 86, alignment: .leading)

                SecureField(L10n.string("settings.clientKey.placeholder", "leer lassen für Pairing"), text: $inputSwitchStore.lgClientKey)
                    .textFieldStyle(.roundedBorder)
            }

            HStack(spacing: 12) {
                Text(L10n.string("settings.macAddress", "MAC"))
                    .font(.subheadline.weight(.medium))
                    .frame(width: 86, alignment: .leading)

                TextField("02:00:00:00:00:01", text: $inputSwitchStore.lgMACAddress)
                    .textFieldStyle(.roundedBorder)
                    .help(L10n.string("settings.macAddress.help", "Für LG Einschalten per Wake-on-LAN."))
            }

            HStack {
                Toggle(
                    L10n.string("settings.secureWebSocket", "Sichere Verbindung (wss :3001)"),
                    isOn: $inputSwitchStore.lgUsesSecureWebSocket
                )
                    .toggleStyle(.checkbox)

                Spacer()

                Button {
                    inputSwitchStore.requestLGPairing()
                } label: {
                    Label(L10n.string("settings.pairing", "Pairing"), systemImage: "link")
                }
                .buttonStyle(.glass)
                .disabled(inputSwitchStore.isWorking || inputSwitchStore.isDiscoveringLG)

                if inputSwitchStore.needsLGPairingRepair {
                    Button {
                        inputSwitchStore.repairLGPairing()
                    } label: {
                        Label(L10n.string("input.lg.repairPairing", "Pairing reparieren"), systemImage: "link.badge.plus")
                    }
                    .buttonStyle(.glass)
                    .disabled(inputSwitchStore.isWorking || inputSwitchStore.isDiscoveringLG)
                }
            }

            HStack(spacing: 8) {
                Label(L10n.string("input.lg.certificateBinding", "Zertifikatsbindung"), systemImage: "checkmark.shield")
                    .font(.subheadline.weight(.medium))

                Text(inputSwitchStore.lgTrustState.localizedTitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)

                Spacer()

                Button {
                    inputSwitchStore.resetLGTrustBinding()
                } label: {
                    Label(L10n.string("input.lg.resetTrust", "Zurücksetzen"), systemImage: "arrow.counterclockwise")
                }
                .buttonStyle(.glass)
                .disabled(
                    inputSwitchStore.isWorking ||
                    inputSwitchStore.lgHost.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ||
                    inputSwitchStore.lgTrustState == .unconfigured
                )
            }

            if inputSwitchStore.needsLGTrustRepair {
                StatusMessageView(
                    message: L10n.string(
                        "input.lg.trustRepair",
                        "Das TV-Zertifikat hat sich geändert. Prüfe, ob du mit dem richtigen LG TV verbunden bist."
                    ),
                    style: .warning
                )
                Button {
                    inputSwitchStore.repairLGTrust()
                } label: {
                    Label(L10n.string("input.lg.repairTrust", "Zertifikat neu vertrauen"), systemImage: "checkmark.shield")
                }
                .buttonStyle(.glass)
                .disabled(inputSwitchStore.isWorking)
            }

            if inputSwitchStore.needsLGPairingRepair {
                StatusMessageView(
                    message: L10n.string(
                        "input.lg.permissionRepair",
                        "LG webOS hat die Berechtigung verweigert. Starte das Pairing neu und bestätige die Anfrage am TV."
                    ),
                    style: .warning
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
        .padding(12)
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    var inputProfileSection: some View {
        InputRoutingSettingsSection(
            inputSwitchStore: inputSwitchStore,
            displayNameStore: displayNameStore,
            dimmingStore: dimmingStore
        )
    }
}

private extension WebOSTrustBindingState {
    var localizedTitle: String {
        switch self {
        case .unconfigured:
            L10n.string("input.lg.trust.unconfigured", "Noch nicht gebunden")
        case .bound:
            L10n.string("input.lg.trust.bound", "Sicher gebunden")
        case .invalidHost:
            L10n.string("input.lg.trust.invalidHost", "Keine lokale Adresse")
        case .unavailable:
            L10n.string("input.lg.trust.unavailable", "Nicht verfügbar")
        }
    }
}
