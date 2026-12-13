import CoreGraphics
import Foundation

/// Command keys the screenshot panel owns while its window is key. The panel is
/// a nonactivating panel, so macOS would otherwise deliver these to whichever app
/// was frontmost before the capture.
enum ScreenshotEditorPanelKey: Equatable, Sendable {
    case escape
    case undo
    case redo
    case copy
    case save
    case saveAs
    case edit

    static func match(keyCode: CGKeyCode, flags: CGEventFlags) -> Self? {
        let relevant = flags.intersection([.maskCommand, .maskShift, .maskControl, .maskAlternate])
        if keyCode == 53, relevant.isEmpty { return .escape }
        guard relevant.contains(.maskCommand),
              !relevant.contains(.maskControl),
              !relevant.contains(.maskAlternate)
        else { return nil }
        let shift = relevant.contains(.maskShift)
        return switch keyCode {
        case 6: shift ? .redo : .undo
        case 8: shift ? nil : .copy
        case 1: shift ? .saveAs : .save
        case 14: shift ? nil : .edit
        default: nil
        }
    }
}

/// Session event tap for the panel's keys. Only the key window's owner may
/// consume them, so working in another app while the capture floats stays intact.
@MainActor
final class ScreenshotEditorKeyEventTap {
    nonisolated let onKey: @MainActor @Sendable (ScreenshotEditorPanelKey) -> Void
    private let activation = ScreenshotEditorKeyTapActivation()
    private var tap: CFMachPort?
    private var source: CFRunLoopSource?

    init(onKey: @escaping @MainActor @Sendable (ScreenshotEditorPanelKey) -> Void) {
        self.onKey = onKey
        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: CGEventMask(1 << CGEventType.keyDown.rawValue),
            callback: Self.callback,
            userInfo: Unmanaged.passUnretained(self).toOpaque()
        ), let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0) else {
            DisplayPilotLog.screenshot.notice("Screenshot panel key tap unavailable; window handling remains active")
            return
        }
        self.tap = tap
        self.source = source
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        DisplayPilotLog.screenshot.debug("Screenshot panel key tap started")
    }

    func setActive(_ active: Bool) {
        activation.set(active)
    }

    func stop() {
        if let tap {
            CGEvent.tapEnable(tap: tap, enable: false)
            CFMachPortInvalidate(tap)
        }
        if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
        tap = nil
        source = nil
    }

    private nonisolated static let callback: CGEventTapCallBack = { _, type, event, info in
        guard let info else { return Unmanaged.passUnretained(event) }
        let monitor = Unmanaged<ScreenshotEditorKeyEventTap>.fromOpaque(info).takeUnretainedValue()
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            Task { @MainActor [weak monitor] in
                if let tap = monitor?.tap { CGEvent.tapEnable(tap: tap, enable: true) }
            }
            return Unmanaged.passUnretained(event)
        }
        guard type == .keyDown, monitor.activation.isActive else {
            return Unmanaged.passUnretained(event)
        }
        let keyCode = CGKeyCode(event.getIntegerValueField(.keyboardEventKeycode))
        guard let key = ScreenshotEditorPanelKey.match(keyCode: keyCode, flags: event.flags) else {
            return Unmanaged.passUnretained(event)
        }
        let onKey = monitor.onKey
        Task { @MainActor in onKey(key) }
        return nil
    }
}

private final class ScreenshotEditorKeyTapActivation: @unchecked Sendable {
    private let lock = NSLock()
    private var active = false

    var isActive: Bool { lock.withLock { active } }

    func set(_ value: Bool) {
        lock.withLock { active = value }
    }
}
