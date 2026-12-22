import AppKit
import Carbon.HIToolbox
import CoreGraphics

struct MediaKeyEvent: Equatable, Sendable {
    let press: MediaKeyPress
    let isKeyUp: Bool
}

enum MediaKeyPress: Equatable, Sendable {
    case brightness(BrightnessKeyDirection)
    case volume(VolumeKeyCommand)

    static func from(
        type: CGEventType,
        event: CGEvent,
        functionKeysAreStandard: Bool = false
    ) -> MediaKeyPress? {
        guard let mediaEvent = mediaEvent(
            from: type,
            event: event,
            functionKeysAreStandard: functionKeysAreStandard
        ), !mediaEvent.isKeyUp else {
            return nil
        }
        return mediaEvent.press
    }

    static func mediaEvent(
        from type: CGEventType,
        event: CGEvent,
        functionKeysAreStandard: Bool = false
    ) -> MediaKeyEvent? {
        if type == .keyDown {
            return fromFunctionKeyEvent(
                event,
                functionKeysAreStandard: functionKeysAreStandard
            ).map { MediaKeyEvent(press: $0, isKeyUp: false) }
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

        let isKeyUp: Bool
        switch keyState {
        case MediaKeyConstants.keyDownState:
            isKeyUp = false
        case MediaKeyConstants.keyUpState:
            isKeyUp = true
        default:
            return nil
        }

        let press: MediaKeyPress
        switch keyCode {
        case MediaKeyConstants.soundUp:
            press = .volume(.up)
        case MediaKeyConstants.soundDown:
            press = .volume(.down)
        case MediaKeyConstants.brightnessUp:
            press = .brightness(.up)
        case MediaKeyConstants.brightnessDown:
            press = .brightness(.down)
        case MediaKeyConstants.mute:
            press = .volume(.mute)
        default:
            return nil
        }
        return MediaKeyEvent(press: press, isKeyUp: isKeyUp)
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
    static let keyUpState = 0x0B
    static let externalBrightnessUp = 144
    static let externalBrightnessDown = 145
    static let soundUp = 0
    static let soundDown = 1
    static let brightnessUp = 2
    static let brightnessDown = 3
    static let mute = 7
}
