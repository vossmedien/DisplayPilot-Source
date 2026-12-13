import SwiftUI

extension InputRoutingSettingsSection {
    var routingMatrix: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(L10n.string("input.routing.matrix", "Monitor-Input-Zuordnung"))
                .font(.caption.weight(.semibold))

            if connectedInputDevices.isEmpty {
                Text(L10n.string(
                    "input.profile.noConnectedDisplays.detail",
                    "Es ist aktuell kein angeschlossener Monitor mit Input-Steuerung verfügbar."
                ))
                .font(.caption)
                .foregroundStyle(.secondary)
            } else {
                ScrollView(.horizontal, showsIndicators: true) {
                    VStack(alignment: .leading, spacing: 6) {
                        matrixHeader

                        ForEach(connectedInputDevices) { device in
                            HStack(spacing: 6) {
                                monitorCell(for: device)

                                ForEach(inputSwitchStore.routingProfiles) { profile in
                                    InputRoutingMatrixCell(
                                        profile: profile,
                                        device: device,
                                        inputSwitchStore: inputSwitchStore
                                    )
                                    .frame(width: profileColumnWidth)
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    var matrixHeader: some View {
        HStack(spacing: 6) {
            Text(L10n.string("input.routing.monitor", "Monitor"))
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.secondary)
                .frame(width: monitorColumnWidth, alignment: .leading)

            ForEach(inputSwitchStore.routingProfiles) { profile in
                Label(inputSwitchStore.profileTitle(for: profile), systemImage: profile.symbolName)
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .frame(width: profileColumnWidth, alignment: .leading)
            }
        }
    }

    func monitorCell(for device: DisplayInputDevice) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(displayNameStore.displayName(for: device.display))
                .font(.caption.weight(.semibold))
                .lineLimit(1)

            Text(device.backend.title)
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .frame(width: monitorColumnWidth, alignment: .leading)
    }
}
