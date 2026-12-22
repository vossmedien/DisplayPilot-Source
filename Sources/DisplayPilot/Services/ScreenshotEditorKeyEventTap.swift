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
    private let activation = ScreenshotEditorKeyTapActivation()
    private let worker: InputEventTapWorker

    init(
        inputDiagnostics: InputEventDiagnostics = LocalHealthMetricsStore.shared.inputEvents,
        onKey: @escaping @MainActor @Sendable (ScreenshotEditorPanelKey) -> Void
    ) {
        // Typing in other apps passes this tap while a capture floats, so it
        // runs on its own thread instead of waiting for the main one.
        worker = InputEventTapWorker(
            eventsOfInterest: CGEventMask(1 << CGEventType.keyDown.rawValue),
            diagnostics: inputDiagnostics,
            kind: .screenshot
        ) { [activation] type, event in
            guard type == .keyDown, activation.isActive else {
                return Unmanaged.passUnretained(event)
            }
            let keyCode = CGKeyCode(event.getIntegerValueField(.keyboardEventKeycode))
            guard let key = ScreenshotEditorPanelKey.match(keyCode: keyCode, flags: event.flags) else {
                return Unmanaged.passUnretained(event)
            }
            Task { @MainActor in onKey(key) }
            return nil
        }
        guard worker.start() else {
            DisplayPilotLog.screenshot.notice("Screenshot panel key tap unavailable; window handling remains active")
            return
        }
        DisplayPilotLog.screenshot.debug("Screenshot panel key tap started")
    }

    func setActive(_ active: Bool) {
        activation.set(active)
    }

    func stop() {
        worker.stop()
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
