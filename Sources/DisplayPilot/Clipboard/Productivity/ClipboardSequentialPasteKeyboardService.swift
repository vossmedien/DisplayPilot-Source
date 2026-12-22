import AppKit
import Combine
import CoreGraphics
import Foundation

enum ClipboardSequentialPasteRuntimeState: Equatable, Sendable {
    case stopped
    case inactive
    case ready(remainingCount: Int)
    case missingPermissions
    case blockedBySecureInput(remainingCount: Int)
    case failed
}

enum ClipboardSequentialPasteError: LocalizedError, Equatable, Sendable {
    case permissionsRequired
    case eventTapUnavailable
    case eventCreationFailed

    var errorDescription: String? {
        switch self {
        case .permissionsRequired:
            L10n.string(
                "clipboard.sequence.error.permissions",
                "Die Einfügereihenfolge benötigt Bedienungshilfen und Eingabeüberwachung."
            )
        case .eventTapUnavailable:
            L10n.string(
                "clipboard.sequence.error.eventTap",
                "Die globale Einfügereihenfolge konnte nicht gestartet werden."
            )
        case .eventCreationFailed:
            L10n.string(
                "clipboard.sequence.error.events",
                "Der nächste Einfügevorgang konnte nicht an macOS übergeben werden."
            )
        }
    }
}

protocol ClipboardSequentialPastePosting: Sendable {
    func postPaste() throws
}

struct NativeClipboardSequentialPastePoster: ClipboardSequentialPastePosting {
    static var pasteKeyCode: CGKeyCode {
        KeyboardLayoutCharacterTranslator.shared.commandKeyCode(for: "v", ansi: 9)
    }

    func postPaste() throws {
        let keyV = Self.pasteKeyCode
        guard let source = CGEventSource(stateID: .combinedSessionState),
              let down = CGEvent(keyboardEventSource: source, virtualKey: keyV, keyDown: true),
              let up = CGEvent(keyboardEventSource: source, virtualKey: keyV, keyDown: false)
        else { throw ClipboardSequentialPasteError.eventCreationFailed }
        for event in [down, up] {
            event.flags = .maskCommand
            event.setIntegerValueField(
                .eventSourceUserData,
                value: ClipboardSequentialPasteKeyboardService.syntheticEventMarker
            )
            event.post(tap: .cghidEventTap)
        }
    }
}

private final class ClipboardSequentialPasteConsumedKeyState: @unchecked Sendable {
    private let lock = NSLock()
    private var consumesNextVKeyUp = false

    func markKeyDown() {
        lock.withLock { consumesNextVKeyUp = true }
    }

    func consumeKeyUp() -> Bool {
        lock.withLock {
            let shouldConsume = consumesNextVKeyUp
            consumesNextVKeyUp = false
            return shouldConsume
        }
    }

    func reset() {
        lock.withLock { consumesNextVKeyUp = false }
    }
}

final class ClipboardSequentialPasteKeyboardService: @unchecked Sendable {
    static let syntheticEventMarker: Int64 = 0x4450_5351_5041

    private let permissionChecker: any PermissionChecking
    private let consumedKeyState = ClipboardSequentialPasteConsumedKeyState()
    private let onPasteRequest: @MainActor @Sendable () -> Void
    private let inputDiagnostics = LocalHealthMetricsStore.shared.inputEvents
    @MainActor private var eventTap: InputEventTapWorker?
    @MainActor private var activeRegistration: UUID?

    init(
        permissionChecker: any PermissionChecking = SystemPermissionChecker(),
        onPasteRequest: @escaping @MainActor @Sendable () -> Void
    ) {
        self.permissionChecker = permissionChecker
        self.onPasteRequest = onPasteRequest
    }

    @MainActor
    func start() throws {
        guard eventTap == nil else { return }
        guard permissionChecker.isAccessibilityTrusted(prompt: false),
              permissionChecker.isInputMonitoringTrusted(prompt: false)
        else { throw ClipboardSequentialPasteError.permissionsRequired }

        let mask = [CGEventType.keyDown, .keyUp].reduce(CGEventMask(0)) { result, type in
            result | CGEventMask(1 << type.rawValue)
        }
        let registration = UUID()
        let tap = InputEventTapWorker(
            eventsOfInterest: mask, diagnostics: inputDiagnostics, kind: .sequentialPaste
        ) { [weak self] type, event in
            guard let self else { return Unmanaged.passUnretained(event) }
            return self.handle(type: type, event: event, registration: registration)
        }
        eventTap = tap
        activeRegistration = registration
        guard tap.start() else {
            activeRegistration = nil
            eventTap = nil
            throw ClipboardSequentialPasteError.eventTapUnavailable
        }
        DisplayPilotLog.clipboard.info("Sequential paste listener started")
    }

    @MainActor
    func stop() {
        activeRegistration = nil
        eventTap?.stop()
        eventTap = nil
        consumedKeyState.reset()
    }

    private func handle(type: CGEventType, event: CGEvent, registration: UUID) -> Unmanaged<CGEvent>? {
        let startedAt = DispatchTime.now().uptimeNanoseconds
        defer { inputDiagnostics.recordCallback(.sequentialPaste, type: type, startedAt: startedAt) }
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            return Unmanaged.passUnretained(event)
        }
        if event.getIntegerValueField(.eventSourceUserData) == Self.syntheticEventMarker {
            return Unmanaged.passUnretained(event)
        }
        let keyCode = CGKeyCode(event.getIntegerValueField(.keyboardEventKeycode))
        guard keyCode == NativeClipboardSequentialPastePoster.pasteKeyCode else { return Unmanaged.passUnretained(event) }
        if type == .keyUp {
            return consumedKeyState.consumeKeyUp() ? nil : Unmanaged.passUnretained(event)
        }
        guard type == .keyDown, Self.isPlainCommandPaste(event.flags) else {
            return Unmanaged.passUnretained(event)
        }
        consumedKeyState.markKeyDown()
        DispatchQueue.main.async { [weak self] in
            guard let self, self.activeRegistration == registration else { return }
            self.onPasteRequest()
        }
        return nil
    }

    private static func isPlainCommandPaste(_ flags: CGEventFlags) -> Bool {
        let relevant = flags.intersection([.maskCommand, .maskControl, .maskAlternate, .maskShift])
        return relevant == .maskCommand
    }
}
