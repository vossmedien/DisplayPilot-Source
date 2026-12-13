import AppKit
import CoreGraphics
import Foundation

final class ClipboardTextExpansionKeyboardService: @unchecked Sendable {
    static let syntheticEventMarker: Int64 = 0x4450_5445_5850

    private let permissionChecker: any PermissionChecking
    private let eventState = ClipboardTextExpansionEventState()
    private let onMatch: @MainActor @Sendable (ClipboardTextExpansionTrigger) -> Void
    private let onFocusMayHaveChanged: @MainActor @Sendable () -> Void
    private var eventTap: CFMachPort?
    private var runLoopSource: CFRunLoopSource?

    init(
        permissionChecker: any PermissionChecking = SystemPermissionChecker(),
        onMatch: @escaping @MainActor @Sendable (ClipboardTextExpansionTrigger) -> Void,
        onFocusMayHaveChanged: @escaping @MainActor @Sendable () -> Void = {}
    ) {
        self.permissionChecker = permissionChecker
        self.onMatch = onMatch
        self.onFocusMayHaveChanged = onFocusMayHaveChanged
    }

    @MainActor
    func start() throws {
        guard eventTap == nil else { return }
        guard permissionChecker.isAccessibilityTrusted(prompt: false),
              permissionChecker.isInputMonitoringTrusted(prompt: false)
        else { throw ClipboardTextExpansionError.permissionsRequired }

        let eventTypes: [CGEventType] = [.keyDown, .leftMouseDown, .rightMouseDown, .otherMouseDown]
        let mask = eventTypes.reduce(CGEventMask(0)) { result, type in
            result | CGEventMask(1 << type.rawValue)
        }
        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .tailAppendEventTap,
            options: .listenOnly,
            eventsOfInterest: mask,
            callback: Self.eventCallback,
            userInfo: Unmanaged.passUnretained(self).toOpaque()
        ) else { throw ClipboardTextExpansionError.eventTapUnavailable }
        guard let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0) else {
            CFMachPortInvalidate(tap)
            throw ClipboardTextExpansionError.eventTapUnavailable
        }

        eventTap = tap
        runLoopSource = source
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        DisplayPilotLog.clipboard.info("Clipboard text expansion listener started")
    }

    @MainActor
    func stop() {
        if let tap = eventTap {
            CGEvent.tapEnable(tap: tap, enable: false)
            CFMachPortInvalidate(tap)
        }
        if let source = runLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes)
        }
        eventTap = nil
        runLoopSource = nil
        eventState.reset()
    }

    func configure(keywords: [ClipboardTextExpansionKeyword]) {
        eventState.configure(keywords: keywords)
    }

    func updateDestination(_ destination: ClipboardTextExpansionDestination?, allowsExpansion: Bool) {
        eventState.updateDestination(destination, allowsExpansion: allowsExpansion)
    }

    func claim(_ trigger: ClipboardTextExpansionTrigger) -> Bool {
        eventState.claim(trigger)
    }

    func cancel(_ trigger: ClipboardTextExpansionTrigger) {
        eventState.cancel(trigger)
    }

    func finishSynthesis() {
        eventState.finishSynthesis()
    }

    func invalidateFocusedElement() {
        eventState.invalidateFocusedElement()
    }

    fileprivate func handle(type: CGEventType, event: CGEvent) {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            Task { @MainActor [weak self] in self?.reenable() }
            return
        }
        guard event.getIntegerValueField(.eventSourceUserData) != Self.syntheticEventMarker else { return }
        guard type == .keyDown else {
            invalidateFocusAndNotify()
            return
        }

        let flags = event.flags
        if !flags.intersection([.maskCommand, .maskControl, .maskAlternate, .maskSecondaryFn]).isEmpty {
            invalidateFocusAndNotify()
            return
        }

        let keyCode = UInt16(event.getIntegerValueField(.keyboardEventKeycode))
        switch keyCode {
        case 51:
            eventState.deleteBackward()
            return
        case 48:
            invalidateFocusAndNotify()
            return
        case 36, 53, 76, 117, 123, 124, 125, 126:
            eventState.resetForUserInput()
            return
        default:
            break
        }

        // NSEvent(cgEvent:) needs the main queue on macOS 27; the tap thread reads
        // the typed string the window server stored in the event instead.
        guard let characters = Self.typedCharacters(of: event),
              !characters.isEmpty,
              characters.unicodeScalars.allSatisfy({ !CharacterSet.controlCharacters.contains($0) })
        else {
            eventState.resetForUserInput()
            return
        }
        guard let trigger = eventState.ingest(characters) else { return }
        Task { @MainActor [onMatch] in onMatch(trigger) }
    }

    static func typedCharacters(of event: CGEvent) -> String? {
        var length = 0
        var buffer = [UniChar](repeating: 0, count: 8)
        event.keyboardGetUnicodeString(maxStringLength: buffer.count, actualStringLength: &length, unicodeString: &buffer)
        return length > 0 ? String(utf16CodeUnits: buffer, count: length) : nil
    }

    private func invalidateFocusAndNotify() {
        eventState.invalidateFocusedElement()
        Task { @MainActor [onFocusMayHaveChanged] in onFocusMayHaveChanged() }
    }

    @MainActor
    private func reenable() {
        guard let eventTap else { return }
        CGEvent.tapEnable(tap: eventTap, enable: true)
    }

    private static let eventCallback: CGEventTapCallBack = { _, type, event, userInfo in
        guard let userInfo else { return Unmanaged.passUnretained(event) }
        let service = Unmanaged<ClipboardTextExpansionKeyboardService>
            .fromOpaque(userInfo)
            .takeUnretainedValue()
        service.handle(type: type, event: event)
        return Unmanaged.passUnretained(event)
    }
}
