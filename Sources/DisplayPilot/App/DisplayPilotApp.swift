import AppIntents
import SwiftUI

@main
struct DisplayPilotApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    init() {
        DisplayPilotAppShortcuts.updateAppShortcutParameters()
    }

    var body: some Scene {
        Settings {
            SettingsView(container: appDelegate.container)
        }
        .commands {
            CommandGroup(replacing: .appSettings) {
                Button(L10n.string("settings.title", "DisplayPilot Einstellungen")) {
                    appDelegate.container.settingsWindowController.show()
                }
                .keyboardShortcut(",", modifiers: .command)
            }
        }
    }
}
