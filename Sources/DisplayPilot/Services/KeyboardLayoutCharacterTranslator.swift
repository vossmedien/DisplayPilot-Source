import Carbon.HIToolbox
import CoreGraphics
import Foundation

/// Resolves the Shift-aware base character of a key event (the semantics of
/// `NSEvent.charactersIgnoringModifiers`) on event-tap threads. Input-source
/// (TIS/TSM) APIs assert the main queue on macOS 27, so the current keyboard
/// layout is copied on the main thread and only `UCKeyTranslate` runs here.
final class KeyboardLayoutCharacterTranslator: @unchecked Sendable {
    static let shared = KeyboardLayoutCharacterTranslator()

    private let lock = NSLock()
    private var layout: (data: Data, keyboardType: UInt32)?
    private var observer: NSObjectProtocol?

    private init() {}

    /// Main thread only. Idempotent; keeps the cached layout current.
    func startObservingLayoutChanges() {
        dispatchPrecondition(condition: .onQueue(.main))
        refreshLayout()
        guard observer == nil else { return }
        observer = DistributedNotificationCenter.default().addObserver(
            forName: NSNotification.Name(kTISNotifySelectedKeyboardInputSourceChanged as String),
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.refreshLayout()
        }
    }

    func characters(for event: CGEvent) -> String? {
        guard let layout = lock.withLock({ layout }) else { return nil }
        let keyCode = UInt16(truncatingIfNeeded: event.getIntegerValueField(.keyboardEventKeycode))
        let modifierState: UInt32 = event.flags.contains(.maskShift) ? UInt32(shiftKey >> 8) & 0xFF : 0
        return Self.translate(
            keyCode: keyCode, modifierState: modifierState,
            layoutData: layout.data, keyboardType: layout.keyboardType
        )
    }

    static func translate(keyCode: UInt16, modifierState: UInt32, layoutData: Data, keyboardType: UInt32) -> String? {
        var deadKeyState: UInt32 = 0
        var length = 0
        var buffer = [UniChar](repeating: 0, count: 4)
        let status = layoutData.withUnsafeBytes { raw -> OSStatus in
            guard let layout = raw.baseAddress?.assumingMemoryBound(to: UCKeyboardLayout.self) else {
                return OSStatus(paramErr)
            }
            return UCKeyTranslate(
                layout, keyCode, UInt16(kUCKeyActionDown), modifierState, keyboardType,
                OptionBits(kUCKeyTranslateNoDeadKeysMask), &deadKeyState, buffer.count, &length, &buffer
            )
        }
        guard status == noErr, length > 0 else { return nil }
        return String(utf16CodeUnits: buffer, count: length)
    }

    private func refreshLayout() {
        let source = TISCopyCurrentKeyboardLayoutInputSource()?.takeRetainedValue()
        var current: (data: Data, keyboardType: UInt32)?
        if let source, let pointer = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData) {
            current = (Unmanaged<CFData>.fromOpaque(pointer).takeUnretainedValue() as Data, UInt32(LMGetKbdType()))
        }
        lock.withLock { layout = current }
    }
}
