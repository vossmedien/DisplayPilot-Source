import Carbon.HIToolbox
import CoreGraphics
import Foundation

enum ScreenshotShortcutOverrideRuntimeState: Equatable, Sendable {
    case inactive
    case active
    case missingPermissions(Set<PermissionKind>)
    case failed
}

enum ScreenshotShortcutOverrideError: LocalizedError, Equatable {
    case permissionsRequired(Set<PermissionKind>)
    case eventTapUnavailable

    var errorDescription: String? {
        switch self {
        case .permissionsRequired(let permissions):
            return L10n.format(
                "screenshot.shortcuts.error.permissions",
                "Für die Übernahme fehlen: %@.",
                permissions.map(\.title).sorted().joined(separator: ", ")
            )
        case .eventTapUnavailable:
            return L10n.string(
                "screenshot.shortcuts.error.eventTap",
                "Die macOS-Screenshot-Kürzel konnten nicht sicher übernommen werden."
            )
        }
    }
}

enum ScreenshotShortcutOverrideAction: String, CaseIterable, Sendable {
    case activeDisplay
    case region
    case captureHub

    var shortcut: AppHotKey {
        switch self {
        case .activeDisplay:
            AppHotKey(keyCode: 20, modifiers: UInt32(shiftKey | cmdKey), keyLabel: "3")
        case .region:
            AppHotKey(keyCode: 21, modifiers: UInt32(shiftKey | cmdKey), keyLabel: "4")
        case .captureHub:
            AppHotKey(keyCode: 23, modifiers: UInt32(shiftKey | cmdKey), keyLabel: "5")
        }
    }

    static func match(keyCode: CGKeyCode, flags: CGEventFlags) -> ScreenshotShortcutOverrideAction? {
        let relevant = flags.intersection([
            .maskCommand, .maskControl, .maskAlternate, .maskShift, .maskSecondaryFn
        ])
        guard relevant == [.maskCommand, .maskShift] else { return nil }
        return switch keyCode {
        case 20: .activeDisplay
        case 21: .region
        case 23: .captureHub
        default: nil
        }
    }
}

private final class ScreenshotShortcutConsumedKeyState: @unchecked Sendable {
    private let lock = NSLock()
    private var keyCodes: Set<CGKeyCode> = []

    func mark(_ keyCode: CGKeyCode) -> Bool {
        lock.withLock { keyCodes.insert(keyCode).inserted }
    }

    func consumeKeyUp(_ keyCode: CGKeyCode) -> Bool {
        lock.withLock { keyCodes.remove(keyCode) != nil }
    }

    func reset() {
        lock.withLock { keyCodes.removeAll() }
    }
}

final class ScreenshotShortcutOverrideService: @unchecked Sendable {
    private let permissionChecker: any PermissionChecking
    private let consumedKeys = ScreenshotShortcutConsumedKeyState()
    private let inputDiagnostics: InputEventDiagnostics
    private let onAction: @MainActor @Sendable (ScreenshotShortcutOverrideAction) -> Void
    private var eventTap: CFMachPort?
    private var runLoopSource: CFRunLoopSource?

    init(
        permissionChecker: any PermissionChecking = SystemPermissionChecker(),
        inputDiagnostics: InputEventDiagnostics = LocalHealthMetricsStore.shared.inputEvents,
        onAction: @escaping @MainActor @Sendable (ScreenshotShortcutOverrideAction) -> Void
    ) {
        self.permissionChecker = permissionChecker
        self.inputDiagnostics = inputDiagnostics
        self.onAction = onAction
    }

    @MainActor
    func start() throws {
        guard eventTap == nil else { return }
        let missing = missingPermissions()
        guard missing.isEmpty else {
            throw ScreenshotShortcutOverrideError.permissionsRequired(missing)
        }

        let mask = [CGEventType.keyDown, .keyUp].reduce(CGEventMask(0)) { result, type in
            result | CGEventMask(1 << type.rawValue)
        }
        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: mask,
            callback: Self.eventCallback,
            userInfo: Unmanaged.passUnretained(self).toOpaque()
        ),
        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        else { throw ScreenshotShortcutOverrideError.eventTapUnavailable }

        eventTap = tap
        runLoopSource = source
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        inputDiagnostics.recordRegistration(.screenshot)
        DisplayPilotLog.hotKey.info("macOS screenshot shortcut override started")
    }

    @MainActor
    func stop() {
        if let eventTap {
            inputDiagnostics.recordStop(.screenshot)
            CGEvent.tapEnable(tap: eventTap, enable: false)
            CFMachPortInvalidate(eventTap)
        }
        if let runLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), runLoopSource, .commonModes)
        }
        eventTap = nil
        runLoopSource = nil
        consumedKeys.reset()
    }

    func missingPermissions() -> Set<PermissionKind> {
        var missing: Set<PermissionKind> = []
        if !permissionChecker.isAccessibilityTrusted(prompt: false) { missing.insert(.accessibility) }
        if !permissionChecker.isInputMonitoringTrusted(prompt: false) { missing.insert(.inputMonitoring) }
        if !permissionChecker.isScreenRecordingTrusted(prompt: false) { missing.insert(.screenRecording) }
        return missing
    }

    private func handle(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        let startedAt = DispatchTime.now().uptimeNanoseconds
        defer { inputDiagnostics.recordCallback(.screenshot, type: type, startedAt: startedAt) }
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            Task { @MainActor [weak self] in self?.reenable() }
            return Unmanaged.passUnretained(event)
        }
        let keyCode = CGKeyCode(event.getIntegerValueField(.keyboardEventKeycode))
        if type == .keyUp {
            return consumedKeys.consumeKeyUp(keyCode) ? nil : Unmanaged.passUnretained(event)
        }
        guard type == .keyDown,
              let action = ScreenshotShortcutOverrideAction.match(keyCode: keyCode, flags: event.flags)
        else { return Unmanaged.passUnretained(event) }
        let missing = missingPermissions()
        guard missing.isEmpty else {
            let names = missing.map(\.rawValue).sorted().joined(separator: ",")
            DisplayPilotLog.hotKey.error(
                "Screenshot shortcut passed to macOS, missing \(names, privacy: .public)"
            )
            return Unmanaged.passUnretained(event)
        }

        let firstPress = consumedKeys.mark(keyCode)
        let isRepeat = event.getIntegerValueField(.keyboardEventAutorepeat) != 0
        if firstPress, !isRepeat {
            Task { @MainActor [onAction] in onAction(action) }
        }
        return nil
    }

    @MainActor
    private func reenable() {
        guard let eventTap else { return }
        CGEvent.tapEnable(tap: eventTap, enable: true)
        inputDiagnostics.recordRecoveryAttempt(.screenshot)
    }

    private static let eventCallback: CGEventTapCallBack = { _, type, event, userInfo in
        guard let userInfo else { return Unmanaged.passUnretained(event) }
        let service = Unmanaged<ScreenshotShortcutOverrideService>
            .fromOpaque(userInfo)
            .takeUnretainedValue()
        return service.handle(type: type, event: event)
    }
}
