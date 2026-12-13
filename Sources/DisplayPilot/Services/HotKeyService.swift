import Carbon.HIToolbox
import Foundation
import OSLog

enum HotKeyServiceError: LocalizedError {
    case registrationFailed(OSStatus)

    var errorDescription: String? {
        switch self {
        case .registrationFailed(let status):
            L10n.format("hotkey.error.registrationFailed", "Globaler Hotkey konnte nicht registriert werden. OSStatus: %d.", status)
        }
    }
}

final class HotKeyService {
    private static let logger = Logger(subsystem: "de.vossmedien.DisplayPilot", category: "HotKey")

    struct Descriptor: Sendable {
        let keyCode: UInt32
        let modifiers: UInt32
        let identifier: UInt32
        let title: String

        init(shortcut: AppHotKey, identifier: UInt32) {
            self.keyCode = shortcut.keyCode
            self.modifiers = shortcut.modifiers
            self.identifier = identifier
            self.title = shortcut.displayTitle
        }
    }

    private let descriptor: Descriptor
    private let onPressed: @Sendable () -> Void
    private var hotKeyRef: EventHotKeyRef?
    private var eventHandlerRef: EventHandlerRef?

    init(
        descriptor: Descriptor,
        onPressed: @escaping @Sendable () -> Void
    ) {
        self.descriptor = descriptor
        self.onPressed = onPressed
    }

    deinit {
        unregister()
    }

    func register() throws {
        unregister()

        var eventType = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )

        let installStatus = InstallEventHandler(
            GetApplicationEventTarget(),
            Self.eventHandler,
            1,
            &eventType,
            Unmanaged.passUnretained(self).toOpaque(),
            &eventHandlerRef
        )

        guard installStatus == noErr else {
            throw HotKeyServiceError.registrationFailed(installStatus)
        }

        let hotKeyID = EventHotKeyID(signature: Self.fourCharCode("DPIL"), id: descriptor.identifier)
        let registerStatus = RegisterEventHotKey(
            descriptor.keyCode,
            descriptor.modifiers,
            hotKeyID,
            GetApplicationEventTarget(),
            0,
            &hotKeyRef
        )

        guard registerStatus == noErr else {
            unregister()
            throw HotKeyServiceError.registrationFailed(registerStatus)
        }

        Self.logger.info("Registered hotkey")
    }

    func unregister() {
        if let hotKeyRef {
            UnregisterEventHotKey(hotKeyRef)
            self.hotKeyRef = nil
        }

        if let eventHandlerRef {
            RemoveEventHandler(eventHandlerRef)
            self.eventHandlerRef = nil
        }
    }

    private func handlePress() {
        let callback = onPressed
        Self.logger.info("Pressed hotkey")
        if Thread.isMainThread {
            callback()
        } else {
            DispatchQueue.main.async {
                callback()
            }
        }
    }

    static let eventHandler: EventHandlerUPP = { _, event, userData in
        guard let userData, let event else {
            return OSStatus(eventNotHandledErr)
        }

        let service = Unmanaged<HotKeyService>
            .fromOpaque(userData)
            .takeUnretainedValue()

        var hotKeyID = EventHotKeyID()
        let status = GetEventParameter(
            event,
            EventParamName(kEventParamDirectObject),
            EventParamType(typeEventHotKeyID),
            nil,
            MemoryLayout<EventHotKeyID>.size,
            nil,
            &hotKeyID
        )

        guard status == noErr, hotKeyID.id == service.descriptor.identifier else {
            return OSStatus(eventNotHandledErr)
        }

        service.handlePress()
        return noErr
    }

    private static func fourCharCode(_ string: String) -> OSType {
        string.utf8.reduce(0) { result, byte in
            (result << 8) + OSType(byte)
        }
    }
}
