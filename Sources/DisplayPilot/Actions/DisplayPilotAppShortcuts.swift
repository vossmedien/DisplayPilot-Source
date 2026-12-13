import AppIntents

struct DisplayPilotAppShortcuts: AppShortcutsProvider {
    static var shortcutTileColor: ShortcutTileColor { .grayBlue }

    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: DisplayPilotPresentationIntent(),
            phrases: [
                "Präsentationsmodus mit \(.applicationName)",
                "Privacy Guard mit \(.applicationName)",
                "Presentation Mode with \(.applicationName)"
            ],
            shortTitle: "Präsentationsmodus",
            systemImageName: "checkmark.shield"
        )
        AppShortcut(
            intent: DisplayPilotApplyWorkspaceIntent(),
            phrases: [
                "Workspace mit \(.applicationName) anwenden",
                "Apply workspace with \(.applicationName)"
            ],
            shortTitle: "Workspace anwenden",
            systemImageName: "rectangle.connected.to.line.below"
        )
        AppShortcut(
            intent: DisplayPilotApplyDisplayPresetIntent(),
            phrases: [
                "Displays mit \(.applicationName) wechseln",
                "Switch displays with \(.applicationName)"
            ],
            shortTitle: "Display-Preset",
            systemImageName: "display.2"
        )
        AppShortcut(
            intent: DisplayPilotClipboardShelfIntent(),
            phrases: [
                "Zwischenablage mit \(.applicationName) öffnen",
                "Open clipboard with \(.applicationName)"
            ],
            shortTitle: "Zwischenablage",
            systemImageName: "clipboard"
        )
        AppShortcut(
            intent: DisplayPilotSmartPasteIntent(),
            phrases: [
                "Smart Paste mit \(.applicationName)",
                "Sicher einfügen mit \(.applicationName)",
                "Smart Paste with \(.applicationName)"
            ],
            shortTitle: "Smart Paste",
            systemImageName: "text.badge.checkmark"
        )
        AppShortcut(
            intent: DisplayPilotWindowSwitcherIntent(),
            phrases: [
                "Fenster mit \(.applicationName) wechseln",
                "Switch windows with \(.applicationName)"
            ],
            shortTitle: "Fensterwechsler",
            systemImageName: "rectangle.stack"
        )
        AppShortcut(
            intent: DisplayPilotSwitchInputIntent(),
            phrases: [
                "Monitor Input mit \(.applicationName) wechseln",
                "Switch monitor input with \(.applicationName)"
            ],
            shortTitle: "Monitor-Input",
            systemImageName: "rectangle.connected.to.line.below"
        )
        AppShortcut(
            intent: DisplayPilotSnapFocusedWindowIntent(),
            phrases: [
                "Fenster mit \(.applicationName) anordnen",
                "Arrange window with \(.applicationName)"
            ],
            shortTitle: "Fenster anordnen",
            systemImageName: "rectangle.inset.filled"
        )
        AppShortcut(
            intent: DisplayPilotAlwaysAwakeIntent(),
            phrases: [
                "Mac mit \(.applicationName) wach halten",
                "Keep Mac awake with \(.applicationName)"
            ],
            shortTitle: "Mac wach halten",
            systemImageName: "cup.and.heat.waves"
        )
        AppShortcut(
            intent: DisplayPilotCaptureScreenTextIntent(),
            phrases: [
                "Bildschirmtext mit \(.applicationName) erfassen",
                "Capture screen text with \(.applicationName)"
            ],
            shortTitle: "Bildschirmtext",
            systemImageName: "text.viewfinder"
        )
    }
}
