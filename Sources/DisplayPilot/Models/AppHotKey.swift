import AppKit
import Carbon.HIToolbox
import Foundation

struct AppHotKey: Codable, Equatable, Hashable, Sendable {
    let keyCode: UInt32
    let modifiers: UInt32
    let keyLabel: String

    var displayTitle: String {
        isUnassigned ? unassignedTitle : "\(modifierSymbols)\(keyLabel)"
    }

    var accessibilityTitle: String {
        isUnassigned ? unassignedTitle : "\(modifierNames) \(keyLabel)"
    }

    private var unassignedTitle: String {
        L10n.string("hotkey.unassigned", "Nicht belegt")
    }

    private var modifierSymbols: String {
        var symbols = ""
        if modifiers & UInt32(controlKey) != 0 { symbols += "⌃" }
        if modifiers & UInt32(optionKey) != 0 { symbols += "⌥" }
        if modifiers & UInt32(shiftKey) != 0 { symbols += "⇧" }
        if modifiers & UInt32(cmdKey) != 0 { symbols += "⌘" }
        return symbols
    }

    private var modifierNames: String {
        var names: [String] = []
        if modifiers & UInt32(controlKey) != 0 { names.append("Ctrl") }
        if modifiers & UInt32(optionKey) != 0 { names.append("Option") }
        if modifiers & UInt32(shiftKey) != 0 { names.append("Shift") }
        if modifiers & UInt32(cmdKey) != 0 { names.append("Cmd") }
        return names.joined(separator: " ")
    }
}

extension AppHotKey {
    func normalized() -> AppHotKey {
        let trimmedLabel = keyLabel.trimmingCharacters(in: .whitespacesAndNewlines)
        let containsControlCharacter = keyLabel.unicodeScalars.contains {
            CharacterSet.controlCharacters.contains($0)
        }
        let fallbackLabel = trimmedLabel.isEmpty || containsControlCharacter
            ? "Key \(keyCode)"
            : trimmedLabel

        return AppHotKey(
            keyCode: keyCode,
            modifiers: modifiers,
            keyLabel: Self.keyCodeLabels[keyCode] ?? fallbackLabel
        )
    }

    static let defaultDisplayToggle = AppHotKey(
        keyCode: 46,
        modifiers: UInt32(controlKey | optionKey | cmdKey),
        keyLabel: "M"
    )

    static let defaultBrightnessReset = AppHotKey(
        keyCode: 15,
        modifiers: UInt32(controlKey | optionKey | cmdKey),
        keyLabel: "R"
    )

    static let defaultDisplayArrangement = AppHotKey(
        keyCode: 2,
        modifiers: UInt32(controlKey | optionKey | cmdKey),
        keyLabel: "D"
    )

    static let defaultSnapHUD = AppHotKey(
        keyCode: 49,
        modifiers: UInt32(controlKey | optionKey | cmdKey),
        keyLabel: "Space"
    )

    static let defaultClipboardShelf = AppHotKey(
        keyCode: 9,
        modifiers: UInt32(shiftKey | cmdKey),
        keyLabel: "V"
    )

    static let defaultPresentationMode = AppHotKey(
        keyCode: 35,
        modifiers: UInt32(controlKey | optionKey | cmdKey),
        keyLabel: "P"
    )

    static let defaultCommandPalette = AppHotKey(
        keyCode: 40,
        modifiers: UInt32(controlKey | optionKey | cmdKey),
        keyLabel: "K"
    )

    static let defaultQuickPanel = AppHotKey(
        keyCode: 12,
        modifiers: UInt32(controlKey | optionKey | cmdKey),
        keyLabel: "Q"
    )

    static func from(event: NSEvent) -> AppHotKey? {
        let modifiers = carbonModifiers(from: event.modifierFlags)
        guard modifiers != 0 else {
            return nil
        }

        return AppHotKey(
            keyCode: UInt32(event.keyCode),
            modifiers: modifiers,
            keyLabel: keyLabel(for: event)
        )
    }

    private static func carbonModifiers(from flags: NSEvent.ModifierFlags) -> UInt32 {
        var modifiers: UInt32 = 0
        if flags.contains(.control) { modifiers |= UInt32(controlKey) }
        if flags.contains(.option) { modifiers |= UInt32(optionKey) }
        if flags.contains(.shift) { modifiers |= UInt32(shiftKey) }
        if flags.contains(.command) { modifiers |= UInt32(cmdKey) }
        return modifiers
    }

    private static func keyLabel(for event: NSEvent) -> String {
        if let label = keyCodeLabels[UInt32(event.keyCode)] {
            return label
        }

        let fallback = event.charactersIgnoringModifiers?
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .uppercased()

        return fallback?.isEmpty == false ? fallback! : "Key \(event.keyCode)"
    }

    private static let keyCodeLabels: [UInt32: String] = [
        0: "A", 1: "S", 2: "D", 3: "F", 4: "H", 5: "G", 6: "Z", 7: "X",
        8: "C", 9: "V", 11: "B", 12: "Q", 13: "W", 14: "E", 15: "R",
        16: "Y", 17: "T", 18: "1", 19: "2", 20: "3", 21: "4", 22: "6",
        23: "5", 24: "=", 25: "9", 26: "7", 27: "-", 28: "8", 29: "0",
        30: "]", 31: "O", 32: "U", 33: "[", 34: "I", 35: "P", 37: "L",
        38: "J", 39: "'", 40: "K", 41: ";", 42: "\\", 43: ",", 44: "/",
        45: "N", 46: "M", 47: ".", 48: "Tab", 49: "Space", 51: "Delete", 53: "Esc",
        71: "Clear", 76: "Enter", 96: "F5", 97: "F6", 98: "F7", 99: "F3",
        100: "F8", 101: "F9", 103: "F11", 105: "F13", 106: "F16",
        107: "F14", 109: "F10", 111: "F12", 113: "F15", 114: "Help",
        115: "Home", 116: "Page Up", 117: "Forward Delete", 118: "F4",
        119: "End", 120: "F2", 121: "Page Down", 122: "F1", 123: "←",
        124: "→", 125: "↓", 126: "↑"
    ]
}

enum HotKeyAction: String, CaseIterable, Codable, Identifiable, Sendable {
    case displayToggle
    case brightnessReset
    case displayArrangement
    case snapHUD
    case presentationMode
    case commandPalette
    case quickPanel
    case switchAudioOutput
    case toggleMicrophoneMute
    case pastePlainText

    var id: String { rawValue }

    var title: String {
        switch self {
        case .displayToggle:
            L10n.string("hotkey.displayToggle.title", "Display-Toggle")
        case .brightnessReset:
            L10n.string("hotkey.brightnessReset.title", "Helligkeit-Reset")
        case .displayArrangement:
            L10n.string("hotkey.displayArrangement.title", "Display-Einstellungen")
        case .snapHUD:
            L10n.string("hotkey.snapHUD.title", "Fenster-Schnellmenü")
        case .presentationMode:
            L10n.string("hotkey.presentationMode.title", "Präsentationsmodus")
        case .commandPalette:
            L10n.string("hotkey.commandPalette.title", "Befehlspalette")
        case .quickPanel:
            L10n.string("hotkey.quickPanel.title", "Quick Panel")
        case .switchAudioOutput:
            L10n.string("hotkey.switchAudioOutput.title", "Tonausgabe wechseln")
        case .toggleMicrophoneMute:
            L10n.string("hotkey.toggleMicrophoneMute.title", "Mikrofon stummschalten")
        case .pastePlainText:
            L10n.string("hotkey.pastePlainText.title", "Ohne Formatierung einsetzen")
        }
    }

    var subtitle: String {
        switch self {
        case .displayToggle:
            L10n.string("hotkey.displayToggle.subtitle", "Wechselt zwischen Nur MacBook und allen Displays.")
        case .brightnessReset:
            L10n.string("hotkey.brightnessReset.subtitle", "Setzt alle visuellen Helligkeitsregler auf 100 %.")
        case .displayArrangement:
            L10n.string("hotkey.displayArrangement.subtitle", "Öffnet die macOS Display-Einstellungen.")
        case .snapHUD:
            L10n.string(
                "hotkey.snapHUD.subtitle",
                "Öffnet das Schnellmenü direkt am fokussierten Fenster."
            )
        case .presentationMode:
            L10n.string(
                "hotkey.presentationMode.subtitle",
                "Schaltet den Privacy-Guard-Präsentationsmodus systemweit ein oder aus."
            )
        case .commandPalette:
            L10n.string(
                "hotkey.commandPalette.subtitle",
                "Sucht und startet DisplayPilot-Aktionen, Workspaces und Automationen."
            )
        case .quickPanel:
            L10n.string(
                "hotkey.quickPanel.subtitle",
                "Öffnet dieselben angehefteten Commands kompakt mit numerischer Schnellwahl."
            )
        case .switchAudioOutput:
            L10n.string("hotkey.switchAudioOutput.subtitle", "Wechselt zum nächsten Ausgabegerät.")
        case .toggleMicrophoneMute:
            L10n.string("hotkey.toggleMicrophoneMute.subtitle", "Schaltet dein Mikrofon stumm und wieder an.")
        case .pastePlainText:
            L10n.string("hotkey.pastePlainText.subtitle", "Setzt den kopierten Text als reinen Text ein.")
        }
    }
}
