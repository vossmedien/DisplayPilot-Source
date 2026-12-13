import SwiftUI

struct WindowSwitcherSettingsSection: View {
    @ObservedObject var settingsStore: DisplayPilotSettingsStore
    @ObservedObject var permissionStore: PermissionStore
    @ObservedObject var windowSwitcherStore: WindowSwitcherStore
    let isRuntimeAvailable: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            SectionHeader(
                title: L10n.string("windowSwitcher.settings.title", "Fensterwechsler"),
                systemImage: "rectangle.on.rectangle"
            )

            Text(
                L10n.string(
                    "windowSwitcher.settings.subtitle",
                    "Windows-ähnliches Umschalten mit Vorschauen, Suche und DisplayPilot-Aktionen."
                )
            )
            .font(.caption)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)

            WindowSwitcherSurfaceExplanationCard(
                isEnabled: settings.wrappedValue.isEnabled && isRuntimeAvailable,
                openSwitcher: {
                    windowSwitcherStore.begin(requiresInputMonitoring: false)
                }
            )

            WindowSwitcherSecureInputWarning(health: windowSwitcherStore.keyboardHealth)
            WindowSwitcherShortcutSettingsCard(settings: settings)
            WindowSwitcherPermissionsSettingsCard(permissionStore: permissionStore)
            WindowSwitcherAppearanceSettingsCard(settings: settings)
            WindowSwitcherFilterSettingsCard(settings: settings)
            WindowSwitcherExclusionSettingsCard(settings: settings)
            WindowSwitcherActionSettingsCard(settings: settings)
        }
        .task {
            windowSwitcherStore.refreshKeyboardHealth()
        }
    }

    private var settings: Binding<WindowSwitcherSettings> {
        Binding(
            get: { settingsStore.settings.windowSwitcher },
            set: { settingsStore.setWindowSwitcherSettings($0) }
        )
    }
}

private struct WindowSwitcherSurfaceExplanationCard: View {
    let isEnabled: Bool
    let openSwitcher: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: "rectangle.stack.badge.play")
                .font(.title3)
                .foregroundStyle(.tint)

            VStack(alignment: .leading, spacing: 5) {
                Text(L10n.string(
                    "windowSwitcher.surfaceScope.title",
                    "Diese Einstellungen gelten für den ⌥-Tab-Fensterwechsler"
                ))
                .font(.subheadline.weight(.semibold))
                Text(L10n.string(
                    "windowSwitcher.surfaceScope.detail",
                    "Schütteln und Control-Option-Klick öffnen das separate Snap-HUD. Dessen Layout ist von Vorschau, Filter und Aktionsleiste hier unabhängig."
                ))
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            }

            Spacer(minLength: 12)

            Button(action: openSwitcher) {
                Label(
                    L10n.string("windowSwitcher.openNow", "Jetzt öffnen und testen"),
                    systemImage: "play.fill"
                )
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.small)
            .disabled(!isEnabled)
            .help(isEnabled
                ? L10n.string("windowSwitcher.openNow.help", "Öffnet den echten Fensterwechsler ohne den globalen Shortcut auszulösen.")
                : L10n.string(
                    "windowSwitcher.openNow.disabled.help",
                    "Aktiviere und entsperre zuerst den Fensterwechsler."
                ))
            .accessibilityIdentifier("window-switcher-open-now")
        }
        .padding(12)
        .background(.blue.opacity(0.08), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}
