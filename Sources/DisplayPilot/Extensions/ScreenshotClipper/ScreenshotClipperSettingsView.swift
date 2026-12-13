import SwiftUI

struct ScreenshotClipperSettingsView: View {
    @Environment(\.featureCenterTextSize) private var featureCenterTextSize
    @ObservedObject var store: ExtensionPlatformStore
    let state: DisplayPilotExtensionSettings
    let openSettings: (SettingsSection) -> Void

    private var configuration: ScreenshotClipperConfiguration {
        ScreenshotClipperConfiguration(configuration: state.configuration)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            Divider()

            Toggle(
                L10n.string(
                    "screenshot.shortcuts.override.title",
                    "macOS-Screenshot-Kürzel mit DisplayPilot übernehmen"
                ),
                isOn: Binding(
                    get: { configuration.replacesSystemScreenshotShortcuts },
                    set: { enabled in
                        store.updateConfiguration(extensionID: .screenshotClipper) {
                            $0[ScreenshotClipperConfiguration.systemShortcutOverrideKey] = .bool(enabled)
                        }
                    }
                )
            )
            .toggleStyle(.switch)
            .accessibilityIdentifier("screenshot-shortcuts-override")

            Text(L10n.string(
                "screenshot.shortcuts.override.detail",
                "Die Übernahme ist bewusst optional. Ohne alle benötigten Freigaben oder bei deaktivierter Funktion bleiben die Apple-Kürzel unverändert."
            ))
            .featureCenterFont(.caption)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)

            if configuration.replacesSystemScreenshotShortcuts {
                VStack(alignment: .leading, spacing: 6) {
                    shortcutRow(.activeDisplay, title: L10n.string(
                        "screenshot.shortcuts.display",
                        "Display unter dem Zeiger im Editor öffnen"
                    ))
                    shortcutRow(.region, title: L10n.string(
                        "screenshot.shortcuts.region",
                        "Bereich wählen und im Editor öffnen"
                    ))
                    shortcutRow(.captureHub, title: L10n.string(
                        "screenshot.shortcuts.hub",
                        "Recorder öffnen, sonst Aufnahmeart wählen"
                    ))
                }
                .padding(9)
                .background(.quaternary, in: RoundedRectangle(cornerRadius: 7, style: .continuous))

                let statusLayout = featureCenterTextSize.usesStackedControls
                    ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
                    : AnyLayout(HStackLayout(spacing: 8))
                statusLayout {
                    shortcutStatus
                    if !featureCenterTextSize.usesStackedControls { Spacer() }
                    if store.screenshotShortcutOverrideState != .active {
                        Button(L10n.string("permission.title", "Berechtigungen")) {
                            openSettings(.permissions)
                        }
                        .buttonStyle(.glass)
                        .controlSize(featureCenterTextSize.usesStackedControls ? .regular : .small)
                    }
                }
            }
        }
        .featureCenterFont(.subheadline)
    }

    private func shortcutRow(_ action: ScreenshotShortcutOverrideAction, title: String) -> some View {
        HStack(spacing: 10) {
            Text(action.shortcut.displayTitle)
                .featureCenterFont(.caption, weight: .semibold, design: .rounded)
                .frame(minWidth: 48 * featureCenterTextSize.scale, alignment: .leading)
                .fixedSize(horizontal: true, vertical: false)
            Text(title)
                .featureCenterFont(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
    }

    @ViewBuilder
    private var shortcutStatus: some View {
        switch store.screenshotShortcutOverrideState {
        case .active:
            statusLabel(
                L10n.string("screenshot.shortcuts.status.active", "Aktiv – Apple-Kürzel werden lokal umgeleitet"),
                systemImage: "checkmark.circle.fill",
                color: .green
            )
        case .missingPermissions(let permissions):
            statusLabel(
                L10n.format(
                    "screenshot.shortcuts.status.permissions",
                    "Apple-Kürzel bleiben aktiv. Fehlend: %@.",
                    permissions.map(\.title).sorted().joined(separator: ", ")
                ),
                systemImage: "exclamationmark.triangle.fill",
                color: .orange
            )
        case .failed:
            statusLabel(
                L10n.string(
                    "screenshot.shortcuts.status.failed",
                    "Apple-Kürzel bleiben aktiv; die sichere Übernahme konnte nicht gestartet werden."
                ),
                systemImage: "xmark.circle.fill",
                color: .red
            )
        case .inactive:
            statusLabel(
                L10n.string(
                    "screenshot.shortcuts.status.inactive",
                    "Apple-Kürzel bleiben aktiv, bis DisplayPilot die Übernahme sicher starten kann."
                ),
                systemImage: "pause.circle",
                color: .secondary
            )
        }
    }

    private func statusLabel(_ title: String, systemImage: String, color: Color) -> some View {
        Label(title, systemImage: systemImage)
            .featureCenterFont(.caption)
            .foregroundStyle(color)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityIdentifier("screenshot-shortcuts-override-status")
    }
}
