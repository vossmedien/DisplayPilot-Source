import AppKit
import CoreGraphics
import Foundation

protocol FinderCutPasteServicing: Sendable {
    @MainActor func start() throws
    @MainActor func stop()
    @MainActor func cancel()
    @MainActor func suspendForSessionSecurity()
    @MainActor func invalidateForSessionSecurity()
    @MainActor func resumeAfterSessionSecurity() throws
    func isArmed() -> Bool
}

extension FinderCutPasteServicing {
    @MainActor func suspendForSessionSecurity() { stop() }
    @MainActor func invalidateForSessionSecurity() { cancel() }
    @MainActor func resumeAfterSessionSecurity() throws { try start() }
}

enum FinderCutPasteServiceError: Error {
    case permissionsRequired
    case eventTapUnavailable
    case sessionSecuritySuspended
}

final class FinderCutPasteEventTapService: FinderCutPasteServicing, @unchecked Sendable {
    static let syntheticEventMarker: Int64 = 0x4450_4643_5554
    static let defaultActionDeadlineNanoseconds: UInt64 = 75_000_000

    let permissionChecker: any PermissionChecking
    let contextResolver: any FinderCutPasteContextResolving
    let pasteboardReader: any FinderCutPastePasteboardReading
    let shortcutPoster: any FinderCutPasteShortcutPosting
    let coordinator: FinderCutPasteCoordinator
    let consumedKeyTracker = FinderCutPasteConsumedKeyTracker()
    let deferredActionGate: FinderCutPasteDeferredActionGate
    let pendingActionOwner: FinderCutPastePendingActionOwner
    let clock: any FinderCutPasteMonotonicClock
    let deadlineScheduler: any FinderCutPasteDeadlineScheduling
    let lifecycleMonitor: any FinderCutPasteLifecycleMonitoring
    let sessionSecurityGate: FinderCutPasteSessionSecurityGate
    let actionDeadlineNanoseconds: UInt64
    let decisionQueue = DispatchQueue(
        label: "de.vossmedien.DisplayPilot.finder-cut-paste-decision",
        qos: .userInitiated
    )
    @MainActor var eventTap: InputEventTapWorker?
    let inputDiagnostics = LocalHealthMetricsStore.shared.inputEvents
    var pasteboardTimer: Timer?
    @MainActor var shouldResumeAfterSecuritySuspension = false
    private var sessionSecurityToken: FinderCutPasteSessionSecurityGate.Token?

    init(
        permissionChecker: any PermissionChecking = SystemPermissionChecker(),
        contextResolver: (any FinderCutPasteContextResolving)? = nil,
        pasteboardReader: (any FinderCutPastePasteboardReading)? = nil,
        shortcutPoster: any FinderCutPasteShortcutPosting = NativeFinderCutPasteShortcutPoster(),
        coordinator: FinderCutPasteCoordinator = FinderCutPasteCoordinator(),
        deferredActionGate: FinderCutPasteDeferredActionGate = FinderCutPasteDeferredActionGate(),
        pendingActionOwner: FinderCutPastePendingActionOwner = FinderCutPastePendingActionOwner(),
        clock: any FinderCutPasteMonotonicClock = SystemFinderCutPasteMonotonicClock(),
        deadlineScheduler: any FinderCutPasteDeadlineScheduling =
            DispatchFinderCutPasteDeadlineScheduler(),
        lifecycleMonitor: (any FinderCutPasteLifecycleMonitoring)? = nil,
        sessionSecurityGate: FinderCutPasteSessionSecurityGate = .shared,
        actionDeadlineNanoseconds: UInt64 = defaultActionDeadlineNanoseconds
    ) {
        let digester = FinderCutPasteSessionDigester()
        self.permissionChecker = permissionChecker
        self.contextResolver = contextResolver ?? NativeFinderCutPasteContextResolver(
            digester: digester
        )
        self.pasteboardReader = pasteboardReader ?? NativeFinderCutPastePasteboardReader(
            digester: digester
        )
        self.shortcutPoster = shortcutPoster
        self.coordinator = coordinator
        self.deferredActionGate = deferredActionGate
        self.pendingActionOwner = pendingActionOwner
        self.clock = clock
        self.deadlineScheduler = deadlineScheduler
        self.lifecycleMonitor = lifecycleMonitor ?? NativeFinderCutPasteLifecycleMonitor()
        self.sessionSecurityGate = sessionSecurityGate
        self.actionDeadlineNanoseconds = actionDeadlineNanoseconds
        sessionSecurityToken = sessionSecurityGate.register { [weak self] in
            self?.purgeSessionSecurityState()
        }
    }

    deinit {
        if let sessionSecurityToken { sessionSecurityGate.unregister(sessionSecurityToken) }
    }

    func isArmed() -> Bool {
        if case .armed = coordinator.state { return true }
        return false
    }

    func handle(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        let startedAt = DispatchTime.now().uptimeNanoseconds
        defer { inputDiagnostics.recordCallback(.finderCutPaste, type: type, startedAt: startedAt) }
        guard !sessionSecurityGate.isSuspended else {
            return Unmanaged.passUnretained(event)
        }
        if FinderCutPasteEventTapPolicy.shouldReenable(after: type) {
            invalidateSecurityState()
            return Unmanaged.passUnretained(event)
        }
        if event.getIntegerValueField(.eventSourceUserData) == Self.syntheticEventMarker {
            return Unmanaged.passUnretained(event)
        }
        let keyCode = CGKeyCode(event.getIntegerValueField(.keyboardEventKeycode))
        if type == .keyUp {
            return consumedKeyTracker.consumeKeyUp(keyCode)
                ? nil
                : Unmanaged.passUnretained(event)
        }
        guard type == .keyDown else { return Unmanaged.passUnretained(event) }

        let classification = FinderCutPasteEventClassifier.classify(
            keyCode: keyCode,
            flags: event.flags,
            isRepeat: event.getIntegerValueField(.keyboardEventAutorepeat) != 0,
            isSynthetic: false,
            isOriginalKeyDownConsumed: consumedKeyTracker.contains(keyCode)
        )
        switch classification {
        case .ignore:
            return Unmanaged.passUnretained(event)
        case .consumeOnly:
            return nil
        case .user(let action):
            return handleUserActionFromEventTap(
                action,
                keyCode: keyCode,
                flags: event.flags,
                originalEvent: event
            )
        }
    }

    private func handleUserActionFromEventTap(
        _ action: FinderCutPasteUserAction,
        keyCode: CGKeyCode,
        flags: CGEventFlags,
        originalEvent: CGEvent
    ) -> Unmanaged<CGEvent>? {
        switch action {
        case .copy, .escape:
            invalidateSecurityState()
            return Unmanaged.passUnretained(originalEvent)
        case .other:
            return Unmanaged.passUnretained(originalEvent)
        case .cut, .paste:
            guard hasRequiredPermissions(),
                  contextResolver.currentFinderProcessIdentifier() != nil,
                  action != .paste || isArmed(),
                  let gateToken = deferredActionGate.token()
            else { return Unmanaged.passUnretained(originalEvent) }
            let nowNanoseconds = clock.nowNanoseconds()
            var identifier: FinderCutPastePendingActionOwner.Identifier?
            _ = deferredActionGate.performIfValid(gateToken) {
                guard !sessionSecurityGate.isSuspended else { return }
                identifier = pendingActionOwner.register(
                    shortcut: FinderCutPasteOriginalShortcut(
                        keyCode: keyCode,
                        flagsRawValue: flags.rawValue
                    ),
                    nowNanoseconds: nowNanoseconds,
                    deadlineNanoseconds: actionDeadlineNanoseconds
                )
                consumedKeyTracker.markKeyDown(keyCode)
            }
            guard let identifier else { return Unmanaged.passUnretained(originalEvent) }
            deferUserAction(action, identifier: identifier, gateToken: gateToken)
            return nil
        }
    }

    private func deferUserAction(
        _ action: FinderCutPasteUserAction,
        identifier: FinderCutPastePendingActionOwner.Identifier,
        gateToken: FinderCutPasteDeferredActionGate.Token
    ) {
        deadlineScheduler.schedule(afterNanoseconds: actionDeadlineNanoseconds) { [weak self] in
            self?.expirePendingActions()
        }
        decisionQueue.async { [self] in
            guard self.deferredActionGate.isValid(gateToken),
                  self.hasRequiredPermissions(),
                  let resolved = self.resolveStableInput(for: action)
            else {
                self.replayPendingAction(identifier)
                return
            }
            applyResolvedAction(
                action,
                resolved: resolved,
                identifier: identifier,
                gateToken: gateToken
            )
        }
    }

    func hasRequiredPermissions() -> Bool {
        permissionChecker.isAccessibilityTrusted(prompt: false) &&
            permissionChecker.isInputMonitoringTrusted(prompt: false)
    }
}
