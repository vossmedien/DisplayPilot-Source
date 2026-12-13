import Foundation

extension AutomationTriggerKind {
    var title: String {
        switch self {
        case .shortcut: L10n.string("automation.triggerKind.shortcut", "Shortcut")
        case .builtInHotKey: L10n.string("automation.triggerKind.builtInHotKey", "App-Hotkey")
        case .displaySetChanged: L10n.string("automation.trigger.displaySetChanged", "Display-Set geändert")
        case .wakeOrUnlock: L10n.string("automation.trigger.wakeOrUnlock", "Wake/Unlock")
        case .dockingChanged: L10n.string("automation.triggerKind.docking", "Docking/Undocking")
        case .networkSSID: L10n.string("automation.triggerKind.network", "WLAN")
        case .powerSource: L10n.string("automation.triggerKind.powerSource", "Stromquelle")
        case .batteryLevel: L10n.string("automation.triggerKind.batteryLevel", "Akkustand")
        case .thermalState: L10n.string("automation.triggerKind.thermal", "Thermal State")
        case .memoryPressure: L10n.string("automation.triggerKind.memoryPressure", "Speicherdruck")
        case .freeStorage: L10n.string("automation.triggerKind.freeStorage", "Freier Speicher")
        case .networkAvailability: L10n.string("automation.triggerKind.networkAvailability", "Netzwerkstatus")
        case .schedule: L10n.string("automation.triggerKind.schedule", "Zeitplan")
        case .appFocused: L10n.string("automation.triggerKind.appFocused", "App fokussiert")
        case .windowFocused: L10n.string("automation.triggerKind.windowFocused", "Fenster fokussiert")
        case .cursorDisplayChanged: L10n.string("automation.trigger.cursorDisplayChanged", "Cursor-Display geändert")
        case .workspaceProfileChanged: L10n.string("automation.trigger.profileChanged", "Profil gewechselt")
        case .windowSwitcherSelection: L10n.string("automation.triggerKind.windowSwitcherSelection", "Fensterwechsler-Auswahl")
        case .clipboardCaptured: L10n.string("automation.triggerKind.clipboardCaptured", "Zwischenablage erfasst")
        }
    }

    var symbolName: String {
        switch self {
        case .shortcut, .builtInHotKey: "keyboard"
        case .displaySetChanged: "display.2"
        case .wakeOrUnlock: "wake"
        case .dockingChanged: "dock.rectangle"
        case .networkSSID: "wifi"
        case .powerSource: "battery.100percent.bolt"
        case .batteryLevel: "battery.25percent"
        case .thermalState: "thermometer.high"
        case .memoryPressure: "memorychip"
        case .freeStorage: "internaldrive"
        case .networkAvailability: "network"
        case .schedule: "calendar.badge.clock"
        case .appFocused: "app.badge"
        case .windowFocused: "macwindow.badge.plus"
        case .cursorDisplayChanged: "cursorarrow.motionlines"
        case .workspaceProfileChanged: "rectangle.connected.to.line.below"
        case .windowSwitcherSelection: "rectangle.stack.badge.play"
        case .clipboardCaptured: "clipboard"
        }
    }
}
