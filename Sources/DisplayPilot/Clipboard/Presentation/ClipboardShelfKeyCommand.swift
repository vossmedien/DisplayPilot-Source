import AppKit
import Foundation

enum ClipboardShelfKeyCommand: Equatable, Sendable {
    case cancel
    case commit
    case copyOnly
    case pastePlainText
    case previous
    case next
    case previousScope
    case nextScope
    case deleteBackward
    case deleteSelection
    case space
    case togglePreview
    case saveSnippet
    case rename
    case quickPaste(Int)
    case clearSearch
    case search(String)

    static func command(for event: NSEvent) -> ClipboardShelfKeyCommand? {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        if flags.contains(.command), let index = quickPasteIndex(for: event.keyCode) {
            return .quickPaste(index)
        }
        switch event.keyCode {
        case 53: return .cancel
        case 36, 76:
            return flags.contains(.shift) || flags.contains(.option) ? .pastePlainText : .commit
        case 123, 126: return .previous
        case 124, 125: return .next
        case 48 where flags.contains(.control):
            return flags.contains(.shift) ? .previousScope : .nextScope
        case 48:
            // Plain Tab stays in the AppKit responder chain so cards and their
            // keyboard-accessible More menus can receive focus.
            return nil
        case 51: return .deleteBackward
        case 117: return .deleteSelection
        case 49: return flags.contains(.option) ? .togglePreview : .space
        case 8 where flags.contains(.command): return .copyOnly
        case 1 where flags.contains(.command): return .saveSnippet
        case 15 where flags.intersection([.command, .control, .option, .shift]) == .command && !event.isARepeat:
            return .rename
        case 3 where flags.contains(.command): return .clearSearch
        default:
            guard !flags.contains(.command), !flags.contains(.control), !flags.contains(.option),
                  let characters = event.characters, !characters.isEmpty,
                  characters.unicodeScalars.allSatisfy({ !CharacterSet.controlCharacters.contains($0) })
            else { return nil }
            return .search(characters)
        }
    }

    private static func quickPasteIndex(for keyCode: UInt16) -> Int? {
        let numberRow: [UInt16] = [18, 19, 20, 21, 23, 22, 26, 28, 25]
        let keypad: [UInt16] = [83, 84, 85, 86, 87, 88, 89, 91, 92]
        return numberRow.firstIndex(of: keyCode) ?? keypad.firstIndex(of: keyCode)
    }
}

enum ClipboardShelfSpaceKeyAction: Equatable, Sendable {
    case togglePreview
    case toggleSequenceSelection
    case appendToSearch

    static func resolve(searchText: String, previewIsVisible: Bool) -> Self {
        if previewIsVisible { return .togglePreview }
        return searchText.isEmpty ? .toggleSequenceSelection : .appendToSearch
    }
}

enum ClipboardShelfTextInputRouting {
    static func forwardsToNativeEditor(
        command: ClipboardShelfKeyCommand?,
        isHorizontalCursorMovement: Bool,
        hasMarkedText: Bool,
        hasSelection: Bool,
        textIsEmpty: Bool
    ) -> Bool {
        if hasMarkedText { return true }
        if isHorizontalCursorMovement { return hasSelection || !textIsEmpty }
        switch command {
        case .search, .rename, nil:
            return true
        case .space, .deleteBackward, .deleteSelection:
            return hasSelection || !textIsEmpty
        case .copyOnly:
            return hasSelection
        default:
            return false
        }
    }
}
