import Foundation

extension AutomationActionKind {
    var title: String {
        switch self {
        case .applyWorkspaceProfile:
            L10n.string("automation.action.applyWorkspace", "Workspace anwenden")
        case .applyDisplayPreset:
            L10n.string("automation.action.applyDisplayPreset", "Display-Layout anwenden")
        case .setDisplayActive:
            L10n.string("automation.action.setDisplayActive", "Display aktivieren")
        case .switchInput:
            L10n.string("automation.action.switchInput", "Input wechseln")
        case .readCurrentInputs:
            L10n.string("automation.action.readCurrentInputs", "Aktuelle Inputs lesen")
        case .setBrightness:
            L10n.string("automation.action.setBrightness", "Helligkeit setzen")
        case .setScaling:
            L10n.string("automation.action.setScaling", "Skalierung setzen")
        case .restoreWindowLayout:
            L10n.string("automation.action.restoreWindowLayout", "Fensterlayout wiederherstellen")
        case .snapFocusedWindow:
            L10n.string("automation.action.snapFocusedWindow", "Fenster snappen")
        case .applyWindowSnapPreset:
            L10n.string("automation.action.applyWindowSnapPreset", "Fensterposition anwenden")
        case .moveFocusedWindowToDisplay:
            L10n.string("automation.action.moveFocusedWindowToDisplay", "Fenster auf Display")
        case .undoLastWindowChange:
            L10n.string("automation.action.undoLastWindowChange", "Fensteränderung rückgängig")
        case .openDisplaySettings:
            L10n.string("automation.action.openDisplaySettings", "Display-Einstellungen öffnen")
        case .setAlwaysAwake:
            L10n.string("automation.action.setAlwaysAwake", "Always Awake setzen")
        case .setFocusedBrightnessKeys:
            L10n.string("automation.action.setFocusedBrightnessKeys", "Cursor-Helligkeit setzen")
        case .setFocusedVolumeKeys:
            L10n.string("automation.action.setFocusedVolumeKeys", "TV/Monitor-Lautstärke per Mac-Tasten setzen")
        case .setAppVolume:
            L10n.string("automation.action.setAppVolume", "App-Lautstärke setzen")
        case .openClipboardShelf:
            L10n.string("automation.action.openClipboardShelf", "Zwischenablage öffnen")
        case .showCleanURL:
            L10n.string("automation.action.showCleanURL", "URL bereinigen")
        case .pauseClipboardCapture:
            L10n.string("automation.action.pauseClipboardCapture", "Zwischenablage pausieren")
        case .resumeClipboardCapture:
            L10n.string("automation.action.resumeClipboardCapture", "Zwischenablage fortsetzen")
        case .runExtension:
            L10n.string("automation.action.runExtension", "Erweiterung ausführen")
        case .runShellScript:
            L10n.string("automation.action.shell", "Befehlsaktion")
        }
    }

    var symbolName: String {
        switch self {
        case .applyWorkspaceProfile:
            "rectangle.connected.to.line.below"
        case .applyDisplayPreset:
            "display.2"
        case .setDisplayActive:
            "display.badge.checkmark"
        case .switchInput:
            "cable.connector"
        case .readCurrentInputs:
            "eye"
        case .setBrightness:
            "sun.max"
        case .setScaling:
            "slider.horizontal.3"
        case .restoreWindowLayout:
            "rectangle.on.rectangle"
        case .snapFocusedWindow:
            "rectangle.split.2x2"
        case .applyWindowSnapPreset:
            "rectangle.inset.filled.and.person.filled"
        case .moveFocusedWindowToDisplay:
            "rectangle.arrowtriangle.2.outward"
        case .undoLastWindowChange:
            "arrow.uturn.backward"
        case .openDisplaySettings:
            "display"
        case .setAlwaysAwake:
            "cup.and.saucer"
        case .setFocusedBrightnessKeys:
            "cursorarrow.motionlines"
        case .setFocusedVolumeKeys:
            "speaker.wave.2"
        case .setAppVolume:
            "slider.vertical.3"
        case .openClipboardShelf:
            "clipboard"
        case .showCleanURL:
            "link.badge.plus"
        case .pauseClipboardCapture:
            "pause.circle"
        case .resumeClipboardCapture:
            "play.circle"
        case .runExtension:
            "puzzlepiece.extension"
        case .runShellScript:
            "terminal"
        }
    }

    var requiresAdvancedMode: Bool {
        self == .runShellScript
    }
}

extension AutomationAction {
    var title: String {
        switch self {
        case .applyWorkspaceProfile:
            return L10n.string("automation.action.applyWorkspace", "Workspace anwenden")
        case .applyDisplayPreset:
            return L10n.string("automation.action.applyDisplayPreset", "Display-Layout anwenden")
        case .setDisplayActive(_, let isActive):
            return isActive
                ? L10n.string("automation.action.displayActiveOn", "Display aktivieren")
                : L10n.string("automation.action.displayActiveOff", "Display deaktivieren")
        case .switchInput:
            return L10n.string("automation.action.switchInput", "Input wechseln")
        case .readCurrentInputs:
            return L10n.string("automation.action.readCurrentInputs", "Aktuelle Inputs lesen")
        case .setBrightness:
            return L10n.string("automation.action.setBrightness", "Helligkeit setzen")
        case .setScaling:
            return L10n.string("automation.action.setScaling", "Skalierung setzen")
        case .restoreWindowLayout:
            return L10n.string("automation.action.restoreWindowLayout", "Fensterlayout wiederherstellen")
        case .snapFocusedWindow(let action):
            return L10n.format("automation.action.snapFocusedWindowValue", "Fenster snappen: %@", action.title)
        case .applyWindowSnapPreset:
            return L10n.string("automation.action.applyWindowSnapPreset", "Fensterposition anwenden")
        case .moveFocusedWindowToDisplay:
            return L10n.string("automation.action.moveFocusedWindowToDisplay", "Fokussiertes Fenster auf Display")
        case .undoLastWindowChange:
            return L10n.string("automation.action.undoLastWindowChange", "Fensteränderung rückgängig")
        case .openDisplaySettings:
            return L10n.string("automation.action.openDisplaySettings", "Display-Einstellungen öffnen")
        case .setAlwaysAwake(let isEnabled):
            return isEnabled
                ? L10n.string("automation.action.alwaysAwakeOn", "Always Awake aktivieren")
                : L10n.string("automation.action.alwaysAwakeOff", "Always Awake deaktivieren")
        case .setFocusedBrightnessKeys(let isEnabled):
            return isEnabled
                ? L10n.string("automation.action.cursorBrightnessOn", "Cursor-Helligkeit aktivieren")
                : L10n.string("automation.action.cursorBrightnessOff", "Cursor-Helligkeit deaktivieren")
        case .setFocusedVolumeKeys(let isEnabled):
            return isEnabled
                ? L10n.string("automation.action.cursorVolumeOn", "TV/Monitor-Lautstärke per Mac-Tasten aktivieren")
                : L10n.string("automation.action.cursorVolumeOff", "TV/Monitor-Lautstärke per Mac-Tasten deaktivieren")
        case .setAppVolume(let command):
            return command.bundleIdentifier.isEmpty
                ? L10n.string("automation.action.setAppVolume", "App-Lautstärke setzen")
                : command.summary
        case .openClipboardShelf:
            return L10n.string("automation.action.openClipboardShelf", "Zwischenablage öffnen")
        case .showCleanURL:
            return L10n.string("automation.action.showCleanURL", "URL bereinigen")
        case .pauseClipboardCapture(let minutes):
            return L10n.format(
                "automation.action.pauseClipboardCaptureMinutes",
                "Zwischenablage %d Minuten pausieren",
                minutes
            )
        case .resumeClipboardCapture:
            return L10n.string("automation.action.resumeClipboardCapture", "Zwischenablage fortsetzen")
        case .runExtension(let extensionID, let commandID):
            let command = BuiltInExtensionCatalog
                .descriptor(id: DisplayPilotExtensionID(rawValue: extensionID))?
                .commands.first { $0.id.rawValue == commandID }
            return command?.title ?? L10n.string("automation.action.runExtension", "Erweiterung ausführen")
        case .runShellScript:
            return L10n.string("automation.action.shell", "Befehlsaktion")
        }
    }
}
