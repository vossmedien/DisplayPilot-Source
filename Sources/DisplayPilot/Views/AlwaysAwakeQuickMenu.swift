import SwiftUI

struct AlwaysAwakeQuickMenu: View {
    @ObservedObject var store: AlwaysAwakeStore
    @State private var isHovered = false
    @Binding var showsClosedLidOptions: Bool

    var body: some View {
        ZStack(alignment: .topTrailing) {
            Button {
                store.setEnabled(!store.isEnabled)
            } label: {
                VStack(spacing: 3) {
                    Image(systemName: store.configuration.closedDisplayModeEnabled ? "laptopcomputer.and.arrow.down" : "cup.and.saucer")
                        .font(.system(size: 15, weight: .semibold))
                    Text(store.quickActionTitle)
                        .font(.caption2.weight(.medium))
                        .lineLimit(1)
                        .minimumScaleFactor(0.68)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(store.isEnabled
                ? L10n.string("alwaysAwake.stop", "Wachhalten beenden")
                : L10n.string("popover.quick.awake", "Wach halten"))
            .accessibilityIdentifier("always-awake-quick-toggle")

            Menu {
                if store.closedLidSnapshot.state == .active {
                    if store.closedLidSnapshot.endsAt != nil {
                        Section(L10n.string("alwaysAwake.power.extendSection", "Zuklappmodus verlängern")) {
                            Button(L10n.string("alwaysAwake.power.extend", "+30 Minuten")) {
                                Task { await store.extendClosedLidSession(by: 1_800) }
                            }
                        }
                        Divider()
                    }
                } else {
                    Section(L10n.string("alwaysAwake.menu.duration", "Wach halten für")) {
                        ForEach(AlwaysAwakeDuration.allCases, id: \.self) { duration in
                            Button {
                                store.start(for: duration)
                            } label: {
                                Label(
                                    duration.localizedTitle,
                                    systemImage: store.configuration.defaultDuration == duration
                                        ? "checkmark"
                                        : duration.systemImage
                                )
                            }
                        }
                    }
                    Divider()
                }

                Button {
                    showsClosedLidOptions.toggle()
                } label: {
                    Label(L10n.string("alwaysAwake.closedDisplay.title", "Zuklappmodus"), systemImage: "laptopcomputer.and.arrow.down")
                }

                if store.isEnabled {
                    Divider()
                    Button(role: .destructive) {
                        store.setEnabled(false)
                    } label: {
                        Label(L10n.string("alwaysAwake.stop", "Wachhalten beenden"), systemImage: "stop.fill")
                    }
                }
            } label: {
                Image(systemName: "chevron.down")
                    .font(.system(size: 8, weight: .bold))
                    .foregroundStyle(.secondary)
                    .frame(width: 17, height: 17)
                    .contentShape(Rectangle())
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .buttonStyle(.plain)
            .padding(.top, 2)
            .padding(.trailing, 2)
            .help(L10n.string("alwaysAwake.menu.options", "Wachhalten-Optionen"))
            .accessibilityLabel(L10n.string("alwaysAwake.menu.options", "Wachhalten-Optionen"))
            .accessibilityIdentifier("always-awake-quick-options")
        }
        .frame(maxWidth: .infinity)
        .frame(height: 42)
        .contentShape(Rectangle())
        .foregroundStyle(store.isEnabled ? .green : .primary)
        .background(buttonFill, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .stroke(store.isEnabled ? Color.green.opacity(0.85) : .primary.opacity(isHovered ? 0.28 : 0.12), lineWidth: store.isEnabled ? 1.3 : 1)
        }
        .onHover { isHovered = $0 }
        .displayPilotAnimation(.snappy(duration: 0.14), value: isHovered)
        .displayPilotAnimation(.snappy(duration: 0.14), value: store.isEnabled)
        .help(L10n.string(
            "alwaysAwake.menu.help",
            "Dauer wählen, Wachhalten beenden oder den geschlossenen Displaybetrieb vorbereiten."
        ))
    }

    private var buttonFill: some ShapeStyle {
        if store.isEnabled {
            return AnyShapeStyle(Color.green.opacity(0.16))
        }
        if isHovered {
            return AnyShapeStyle(.primary.opacity(0.08))
        }
        return AnyShapeStyle(.thinMaterial)
    }
}
