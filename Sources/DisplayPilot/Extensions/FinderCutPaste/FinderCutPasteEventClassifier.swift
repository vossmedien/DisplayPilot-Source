import CoreGraphics
import Foundation

enum FinderCutPasteKeyboardAction: Equatable, Sendable {
    case user(FinderCutPasteUserAction)
    case consumeOnly
    case ignore
}

enum FinderCutPasteEventClassifier {
    static var keyC: CGKeyCode { KeyboardLayoutCharacterTranslator.shared.commandKeyCode(for: "c", ansi: 8) }
    static var keyV: CGKeyCode { KeyboardLayoutCharacterTranslator.shared.commandKeyCode(for: "v", ansi: 9) }
    static var keyX: CGKeyCode { KeyboardLayoutCharacterTranslator.shared.commandKeyCode(for: "x", ansi: 7) }
    static let keyEscape: CGKeyCode = 53

    static func classify(
        keyCode: CGKeyCode,
        flags: CGEventFlags,
        isRepeat: Bool,
        isSynthetic: Bool,
        isOriginalKeyDownConsumed: Bool = false
    ) -> FinderCutPasteKeyboardAction {
        guard !isSynthetic else { return .ignore }
        if keyCode == keyEscape, !flags.contains(.maskCommand) {
            return .user(.escape)
        }
        guard isCommandOnly(flags) else { return .user(.other) }
        if isRepeat, keyCode == keyX || keyCode == keyV {
            return isOriginalKeyDownConsumed ? .consumeOnly : .ignore
        }
        switch keyCode {
        case keyX: return .user(.cut)
        case keyV: return .user(.paste)
        case keyC: return .user(.copy)
        default: return .user(.other)
        }
    }

    private static func isCommandOnly(_ flags: CGEventFlags) -> Bool {
        let disallowed: CGEventFlags = [
            .maskAlternate, .maskControl, .maskSecondaryFn, .maskShift
        ]
        return flags.contains(.maskCommand) && flags.intersection(disallowed).isEmpty
    }
}

enum FinderCutPasteEventTapPolicy {
    static func shouldReenable(after type: CGEventType) -> Bool {
        type == .tapDisabledByTimeout || type == .tapDisabledByUserInput
    }
}
