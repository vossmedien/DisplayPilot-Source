import SwiftUI

extension SettingsView {
    /// Switched-off displays vanish from macOS System Settings; this is their way back.
    @ViewBuilder
    var switchedOffDisplaysSection: some View {
        if !displayStore.snapshot.disabledDisplays.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                SectionHeader(
                    title: L10n.string("settings.displays.switchedOff", "Ausgeschaltete Monitore"),
                    systemImage: "power"
                )
                Text(L10n.string(
                    "display.switchedOff.detail",
                    "Dieses Display ist angeschlossen, aber per Software ausgeschaltet. macOS blendet es aus, auch nach erneutem Einstecken."
                ))
                .font(.caption)
                .foregroundStyle(.secondary)

                ForEach(displayStore.snapshot.disabledDisplays) { display in
                    HStack(spacing: 12) {
                        Label(
                            switchedOffDisplayName(display),
                            systemImage: display.knownIdentity == .lg ? "tv" : "display"
                        )
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.secondary)

                        Spacer()

                        Button {
                            displayStore.reactivateDisabledDisplay(display)
                        } label: {
                            Label(L10n.string("display.switchedOff.reactivate", "Wieder einschalten"), systemImage: "power")
                        }
                        .buttonStyle(.glassProminent)
                        .disabled(displayStore.isWorking)
                        .accessibilityIdentifier("settings-display-reactivate-\(display.displayID)")
                    }
                }
            }
            .padding(12)
            .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
    }

    func switchedOffDisplayName(_ display: DisabledDisplay) -> String {
        display.knownIdentity.map { displayNameStore.displayName(for: $0) }
            ?? L10n.format("display.unnamed", "Display %u", display.displayID)
    }
}
