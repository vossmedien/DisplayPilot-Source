import Carbon.HIToolbox
import CoreGraphics
import Foundation

extension FocusedMediaKeyService {
    nonisolated static func functionKeysAreStandard() -> Bool {
        UserDefaults.standard.bool(forKey: "com.apple.keyboard.fnState")
    }

    nonisolated static func isBrightnessFunctionKeyCode(_ keyCode: Int64) -> Bool {
        switch keyCode {
        case Int64(kVK_F1), Int64(kVK_F2), Int64(kVK_F14), Int64(kVK_F15), 144, 145:
            true
        default:
            false
        }
    }

    nonisolated static func mediaKeyPress(
        type: CGEventType,
        event: CGEvent,
        functionKeysAreStandard: () -> Bool = { FocusedMediaKeyService.functionKeysAreStandard() }
    ) -> MediaKeyPress? {
        guard let mediaEvent = mediaKeyEvent(
            type: type,
            event: event,
            functionKeysAreStandard: functionKeysAreStandard
        ), !mediaEvent.isKeyUp else {
            return nil
        }
        return mediaEvent.press
    }

    nonisolated static func mediaKeyEvent(
        type: CGEventType,
        event: CGEvent,
        functionKeysAreStandard: () -> Bool = { FocusedMediaKeyService.functionKeysAreStandard() }
    ) -> MediaKeyEvent? {
        if type == .keyDown {
            guard isBrightnessFunctionKeyCode(event.getIntegerValueField(.keyboardEventKeycode)) else {
                return nil
            }
            return MediaKeyPress.mediaEvent(
                from: type,
                event: event,
                functionKeysAreStandard: functionKeysAreStandard()
            )
        }
        return MediaKeyPress.mediaEvent(from: type, event: event)
    }
}
