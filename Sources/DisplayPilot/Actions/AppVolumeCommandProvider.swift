import Foundation

/// Command palette entries for the app mixer: mute/unmute and reset for each
/// playing or remembered app, plus opening the complete mixer.
@MainActor
final class AppVolumeCommandProvider: DisplayPilotCommandProviding {
    let id = "appVolume"

    func immediateCommands(for context: DisplayPilotCommandSearchContext) -> [DisplayPilotCommand]? {
        guard let store = AppVolumeStore.shared, store.isAvailable else { return [] }
        let keywords = ["lautstärke", "volume", "stumm", "mute", "audio", "mixer", "leiser", "lauter"]
        var commands = [DisplayPilotCommand(
            id: "appVolume.openMixer",
            title: L10n.string("commandPalette.appVolume.open", "Lautstärke pro App öffnen"),
            subtitle: nil,
            systemImage: "slider.vertical.3",
            group: .settings,
            keywords: keywords,
            request: .openSettings(.audio),
            confirmationMessage: nil,
            providerID: id
        )]
        for app in store.selectableApps {
            let isMuted = store.isMuted(app.bundleIdentifier)
            let toggle = AppVolumeAutomationCommand(
                bundleIdentifier: app.bundleIdentifier, appName: app.name,
                mode: isMuted ? .unmute : .mute, level: store.level(for: app.bundleIdentifier)
            )
            commands.append(command(toggle, image: isMuted ? "speaker.wave.2" : "speaker.slash", keywords: keywords + [app.name]))
            if store.settings.byBundleIdentifier[app.bundleIdentifier]?.isAdjusted == true {
                let reset = AppVolumeAutomationCommand(bundleIdentifier: app.bundleIdentifier, appName: app.name, mode: .reset, level: 1)
                commands.append(command(reset, image: "arrow.uturn.backward", keywords: keywords + [app.name]))
            }
        }
        return commands
    }

    func commands(for context: DisplayPilotCommandSearchContext) async -> [DisplayPilotCommand] {
        immediateCommands(for: context) ?? []
    }

    private func command(_ value: AppVolumeAutomationCommand, image: String, keywords: [String]) -> DisplayPilotCommand {
        DisplayPilotCommand(
            id: "appVolume.\(value.mode.rawValue).\(value.bundleIdentifier)",
            title: value.summary,
            subtitle: L10n.string("appVolume.title", "Lautstärke pro App"),
            systemImage: image,
            group: .applications,
            keywords: keywords,
            request: .setAppVolume(value),
            confirmationMessage: nil,
            providerID: id
        )
    }
}
