import AppKit
import Carbon.HIToolbox
import CoreGraphics
import Foundation
import OSLog

@MainActor
final class WindowSwitcherKeyboardService {
    private static let logger = Logger(subsystem: "de.vossmedien.DisplayPilot", category: "WindowSwitcherKeyboard")

    let permissionChecker: PermissionChecking
    let secureInputChecker: any WindowSwitcherSecureInputChecking
    nonisolated let now: @Sendable () -> Date
    nonisolated let inputDiagnostics: InputEventDiagnostics
    nonisolated let inputState = WindowSwitcherKeyboardState()
    let onBegin: @MainActor @Sendable (WindowSwitcherShortcut, Bool) -> Void
    let onAdvance: @MainActor @Sendable (Bool) -> Void
    let onCommit: @MainActor @Sendable () -> Void
    let onCancel: @MainActor @Sendable () -> Void
    let onAction: @MainActor @Sendable (WindowSwitcherAction) -> Void
    let onSearchCharacter: @MainActor @Sendable (String) -> Void
    let onDeleteSearchCharacter: @MainActor @Sendable () -> Void

    var eventTap: InputEventTapWorker?
    var deliveringAction: WindowSwitcherKeyboardState.PendingAction?

    init(
        permissionChecker: PermissionChecking = SystemPermissionChecker(),
        onBegin: @escaping @MainActor @Sendable (WindowSwitcherShortcut, Bool) -> Void,
        onAdvance: @escaping @MainActor @Sendable (Bool) -> Void,
        onCommit: @escaping @MainActor @Sendable () -> Void,
        onCancel: @escaping @MainActor @Sendable () -> Void,
        onAction: @escaping @MainActor @Sendable (WindowSwitcherAction) -> Void,
        onSearchCharacter: @escaping @MainActor @Sendable (String) -> Void,
        onDeleteSearchCharacter: @escaping @MainActor @Sendable () -> Void,
        secureInputChecker: any WindowSwitcherSecureInputChecking = SystemWindowSwitcherSecureInputChecker(),
        now: @escaping @Sendable () -> Date = { Date() },
        inputDiagnostics: InputEventDiagnostics = LocalHealthMetricsStore.shared.inputEvents
    ) {
        self.permissionChecker = permissionChecker
        self.secureInputChecker = secureInputChecker
        self.now = now
        self.inputDiagnostics = inputDiagnostics
        self.onBegin = onBegin
        self.onAdvance = onAdvance
        self.onCommit = onCommit
        self.onCancel = onCancel
        self.onAction = onAction
        self.onSearchCharacter = onSearchCharacter
        self.onDeleteSearchCharacter = onDeleteSearchCharacter
    }

    @discardableResult
    func start(settings: WindowSwitcherSettings) throws -> WindowSwitcherKeyboardHealth {
        self.settings = settings.normalized()
        guard self.settings.isEnabled else {
            tearDownEventTap()
            inputState.withLock {
                inputState.health.isConfiguredEnabled = false
                inputState.health.registrationError = nil
            }
            return refreshHealth()
        }

        inputState.withLock {
            inputState.health.isConfiguredEnabled = true
            inputState.health.registrationError = nil
        }
        _ = refreshHealth()

        guard permissionChecker.isInputMonitoringTrusted(prompt: false) else {
            let error = WindowSwitcherServiceError.inputMonitoringPermissionRequired
            recordRegistrationError(error)
            throw error
        }

        if eventTap != nil {
            return refreshHealth()
        }

        let mask =
            CGEventMask(1 << CGEventType.keyDown.rawValue) |
            CGEventMask(1 << CGEventType.keyUp.rawValue) |
            CGEventMask(1 << CGEventType.flagsChanged.rawValue)

        inputState.withLock {
            inputState.invalidateActions()
            inputState.acceptsEvents = true
        }
        let tap = InputEventTapWorker(
            eventsOfInterest: mask, diagnostics: inputDiagnostics, kind: .windowSwitcher
        ) { [weak self] type, event in
            guard let self else { return Unmanaged.passUnretained(event) }
            return self.handle(type: type, event: event)
        }
        eventTap = tap
        guard tap.start() else {
            tearDownEventTap()
            let error = WindowSwitcherServiceError.inputMonitoringPermissionRequired
            recordRegistrationError(error)
            throw error
        }
        let health = refreshHealth()
        if health.status == .blockedBySecureInput {
            Self.logger.warning("Window switcher event tap is blocked by macOS Secure Input")
        } else {
            Self.logger.info("Window switcher event tap started")
        }
        return health
    }

    @discardableResult
    func update(settings: WindowSwitcherSettings) throws -> WindowSwitcherKeyboardHealth {
        let normalized = settings.normalized()
        self.settings = normalized
        if normalized.isEnabled {
            return try start(settings: normalized)
        }
        tearDownEventTap()
        inputState.withLock {
            inputState.health.isConfiguredEnabled = false
            inputState.health.registrationError = nil
        }
        return refreshHealth()
    }

    func stop() {
        tearDownEventTap()
        inputState.withLock { inputState.health.isConfiguredEnabled = false }
        _ = refreshHealth()
    }

    private func tearDownEventTap() {
        inputState.withLock {
            inputState.acceptsEvents = false
            inputState.invalidateActions()
            inputState.activeShortcut = nil
            inputState.isOverlayActive = false
            inputState.pendingShortcutKeyUps.removeAll()
            inputState.suppressedKeyUps.removeAll()
        }
        // Never hold the state lock while waiting for an in-flight callback.
        eventTap?.stop()
        eventTap = nil
    }

    func setOverlayPresented(_ isPresented: Bool) {
        inputState.withLock {
            if let deliveringAction {
                guard deliveringAction.generation == inputState.generation,
                      deliveringAction.overlayID == inputState.overlayID else { return }
                // A delayed onBegin must not reopen a cycle already ended by
                // the worker's modifier release; old commits cannot close a new one.
                if isPresented { return }
            }
            if isPresented {
                if !inputState.isOverlayActive { inputState.overlayID &+= 1 }
            } else {
                if deliveringAction == nil || inputState.isOverlayActive {
                    inputState.invalidateActions()
                }
                inputState.activeShortcut = nil
                inputState.pendingShortcutKeyUps.removeAll()
            }
            inputState.isOverlayActive = isPresented
        }
    }
}
