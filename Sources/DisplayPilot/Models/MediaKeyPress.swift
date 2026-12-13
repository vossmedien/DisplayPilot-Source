import AppKit
import Carbon.HIToolbox
import CoreGraphics

enum MediaKeyPress: Equatable, Sendable {
    case brightness(BrightnessKeyDirection)
    case volume(VolumeKeyCommand)

    static func from(
        type: CGEventType,
        event: CGEvent,
        functionKeysAreStandard: Bool = false
    ) -> MediaKeyPress? {
        if type == .keyDown {
            return fromFunctionKeyEvent(
                event,
                functionKeysAreStandard: functionKeysAreStandard
            )
        }

        // Read subtype/data1 straight from the CGEvent: NSEvent(cgEvent:) runs
        // TSM caps-lock handling, which asserts the main queue on macOS 27 and
        // crashed this background tap. The field numbers are undocumented;
        // MediaKeyPressTests round-trip them through NSEvent so a change fails.
        guard event.type.rawValue == UInt32(NSEvent.EventType.systemDefined.rawValue),
              event.getIntegerValueField(MediaKeyConstants.subtypeField)
                == Int64(MediaKeyConstants.auxControlButtonSubtype)
        else {
            return nil
        }

        let data = UInt32(truncatingIfNeeded: event.getIntegerValueField(MediaKeyConstants.data1Field))
        let keyCode = Int((data & 0xFFFF_0000) >> 16)
        let keyState = Int((data & 0x0000_FF00) >> 8)

        // Auto-repeat arrives as key-down with the repeat flag; key-up (0x0B)
        // must not count as a second step.
        guard keyState == MediaKeyConstants.keyDownState else {
            return nil
        }

        switch keyCode {
        case MediaKeyConstants.soundUp:
            return .volume(.up)
        case MediaKeyConstants.soundDown:
            return .volume(.down)
        case MediaKeyConstants.brightnessUp:
            return .brightness(.up)
        case MediaKeyConstants.brightnessDown:
            return .brightness(.down)
        case MediaKeyConstants.mute:
            return .volume(.mute)
        default:
            return nil
        }
    }

    private static func fromFunctionKeyEvent(
        _ event: CGEvent,
        functionKeysAreStandard: Bool
    ) -> MediaKeyPress? {
        let keyCode = Int(event.getIntegerValueField(.keyboardEventKeycode))
        switch keyCode {
        case MediaKeyConstants.externalBrightnessDown:
            return .brightness(.down)
        case MediaKeyConstants.externalBrightnessUp:
            return .brightness(.up)
        default:
            break
        }

        guard !functionKeysAreStandard else {
            return nil
        }

        switch keyCode {
        case Int(kVK_F1), Int(kVK_F14):
            return .brightness(.down)
        case Int(kVK_F2), Int(kVK_F15):
            return .brightness(.up)
        default:
            return nil
        }
    }
}

enum BrightnessKeyDirection: Equatable, Sendable {
    case up
    case down
}

enum VolumeKeyCommand: Equatable, Sendable {
    case up
    case down
    case mute

    var delta: Double? {
        switch self {
        case .up:
            return 1.0 / 16.0
        case .down:
            return -1.0 / 16.0
        case .mute:
            return nil
        }
    }
}

private enum MediaKeyConstants {
    static let auxControlButtonSubtype: Int16 = 8
    static let subtypeField = CGEventField(rawValue: 99)!
    static let data1Field = CGEventField(rawValue: 149)!
    static let keyDownState = 0x0A
    static let externalBrightnessUp = 144
    static let externalBrightnessDown = 145
    static let soundUp = 0
    static let soundDown = 1
    static let brightnessUp = 2
    static let brightnessDown = 3
    static let mute = 7
}
