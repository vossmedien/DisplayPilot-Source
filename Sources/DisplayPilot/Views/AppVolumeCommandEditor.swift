import SwiftUI

/// Edits one app-volume command for automations and scenes.
struct AppVolumeCommandEditor: View {
    let command: AppVolumeAutomationCommand
    let onChange: (AppVolumeAutomationCommand) -> Void

    private var apps: [(bundleIdentifier: String, name: String)] {
        var apps = AppVolumeStore.shared?.selectableApps ?? []
        if !command.bundleIdentifier.isEmpty, !apps.contains(where: { $0.bundleIdentifier == command.bundleIdentifier }) {
            apps.insert((command.bundleIdentifier, command.appName.isEmpty ? command.bundleIdentifier : command.appName), at: 0)
        }
        return apps
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Picker(L10n.string("appVolume.command.app", "App"), selection: Binding(
                get: { command.bundleIdentifier },
                set: { bundle in
                    var next = command
                    next.bundleIdentifier = bundle
                    next.appName = apps.first { $0.bundleIdentifier == bundle }?.name ?? bundle
                    onChange(next)
                }
            )) {
                Text(L10n.string("appVolume.command.chooseApp", "App wählen …")).tag("")
                ForEach(apps, id: \.bundleIdentifier) { app in
                    Text(app.name).tag(app.bundleIdentifier)
                }
            }
            .pickerStyle(.menu)
            .accessibilityIdentifier("automation-app-volume-app")

            Picker(L10n.string("appVolume.command.mode", "Aktion"), selection: Binding(
                get: { command.mode },
                set: { mode in
                    var next = command
                    next.mode = mode
                    onChange(next)
                }
            )) {
                ForEach(AppVolumeAutomationCommand.Mode.allCases) { mode in
                    Text(mode.title).tag(mode)
                }
            }
            .pickerStyle(.segmented)

            if command.mode == .setLevel {
                HStack {
                    Slider(value: Binding(
                        get: { command.level },
                        set: { level in
                            var next = command
                            next.level = level
                            onChange(next)
                        }
                    ), in: 0...(AppVolumeStore.shared?.settings.maximumLevel ?? 1), step: 0.05)
                    .accessibilityLabel(L10n.format("appVolume.sliderFor", "Lautstärke für %@", command.appName))
                    Text(L10n.format("appVolume.percent", "%d %%", Int((command.level * 100).rounded())))
                        .font(.caption.monospacedDigit())
                        .frame(minWidth: 44, alignment: .trailing)
                }
            }
        }
    }
}
