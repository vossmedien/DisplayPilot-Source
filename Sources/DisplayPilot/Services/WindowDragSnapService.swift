import AppKit
import CoreGraphics
import Foundation
import OSLog

@MainActor
final class WindowDragSnapService {
    static let logger = Logger(subsystem: "de.vossmedien.DisplayPilot", category: "WindowDragSnap")
    static let minimumDragDistance = 32.0
    static let evaluationInterval: TimeInterval = 0.045
    static let windowTabGroupMergeHoverDuration: TimeInterval = 0.3
    static let windowTabGroupMergeEvaluationInterval: TimeInterval = 1.0 / 60.0
    static let nativeDragSettlementDelayNanoseconds: UInt64 = 80_000_000
    nonisolated static let continuousNow = ContinuousSecondsClock.makeNow()

    nonisolated let eventTapState = WindowDragSnapEventTapState()
    nonisolated let eventDeliveryQueue = WindowDragSnapEventDeliveryQueue()
    nonisolated let dragEscapeState = WindowDragSnapEscapeState()
    nonisolated let pointerRelay = WindowDragSnapPointerRelay()
    nonisolated let inputDiagnostics: InputEventDiagnostics
    let windowLayoutStore: WindowLayoutStore
    let windowTabGroupStore: WindowTabGroupStore?
    weak var windowTabGroupDragTracker: (any WindowTabGroupNativeDragTracking)?
    let permissionChecker: PermissionChecking
    let mergeHoverDuration: TimeInterval
    let overlayController = WindowDragSnapOverlayController()
    var settings = WindowManagementSettings()
    var pointerEventWorker: InputEventTapWorker?
    var escapeEventWorker: InputEventTapWorker?
    var dragStartLocation: CGPoint? {
        didSet {
            movementRetry?.cancel()
            movementRetry = nil
            moveConfirmed = false
            movementExecutor.cancel()
            movementChecks = 0
            moveSource = nil
        }
    }
    var moveSource: WindowActionTarget?
    var moveConfirmed = false
    var mouseDownTime: TimeInterval = 0
    let movementExecutor = WindowDragMergeSnapshotExecutor()
    var movementChecks = 0
    var movementRetry: Task<Void, Never>?
    var dragDirectionTracker = WindowDragDirectionTracker()
    var dragStartVisibleFrame: CGRect?
    var currentTarget: WindowDragSnapTarget?
    var lastConstraintEvaluationAt: TimeInterval = -Double.infinity
    var snapActivationGate = WindowDragSnapActivationGate()
    var snapActivationTask: Task<Void, Never>?
    var snapActivationScheduledDeadline: TimeInterval?
    var snapActivationGeneration: UInt64 = 0
    var pendingModifierTarget: WindowActionTarget?
    var pendingGestureTarget: WindowActionTarget?
    var pendingGestureUndoSnapshot: WindowGestureUndoSnapshot?
    var pendingDragTarget: WindowActionTarget?
    var dragCompletionTask: Task<Void, Never>?
    var interactiveHUDTargetPrewarmTask: Task<Void, Never>?
    var shakeRecognizer = WindowShakeGestureRecognizer()
    var lastShakePresentationAt: TimeInterval = -Double.infinity
    var isShakeHUDActive = false
    var pendingGestureArmAttempted = false
    var receivedGestureDrag = false
    var mergeCandidateTarget: WindowActionTarget?
    var mergeCandidateSince: TimeInterval?
    var mergeReadyTarget: WindowActionTarget?
    var lastMergeEvaluationAt: TimeInterval = -Double.infinity
    var mergeHoverTask: Task<Void, Never>?
    var mergeSnapshot: WindowDragMergeSnapshot?
    let mergeSnapshotExecutor = WindowDragMergeSnapshotExecutor()
    var mergeSnapshotTask: Task<Void, Never>?
    var mergeSnapshotGeneration: UInt64 = 0
    var lastMergeDiagnostic: String?
    var isWindowTabStripGesture = false
    var hasStartedWindowTabGroupNativeDrag = false

    init(
        windowLayoutStore: WindowLayoutStore = .shared,
        windowTabGroupStore: WindowTabGroupStore? = nil,
        windowTabGroupDragTracker: (any WindowTabGroupNativeDragTracking)? = nil,
        permissionChecker: PermissionChecking = SystemPermissionChecker(),
        mergeHoverDuration: TimeInterval = WindowDragSnapService.windowTabGroupMergeHoverDuration,
        inputDiagnostics: InputEventDiagnostics = LocalHealthMetricsStore.shared.inputEvents
    ) {
        self.windowLayoutStore = windowLayoutStore
        self.windowTabGroupStore = windowTabGroupStore
        self.windowTabGroupDragTracker = windowTabGroupDragTracker
        self.permissionChecker = permissionChecker
        self.mergeHoverDuration = max(0, mergeHoverDuration)
        self.inputDiagnostics = inputDiagnostics
    }

    func update(settings: WindowManagementSettings) {
        self.settings = settings.normalized()
        resetDragSnapActivation()
        eventTapState.configure(settings: self.settings, geometries: WindowDragSnapScreenGeometry.current())
        if Self.requiresEventTap(
            settings: self.settings,
            hasWindowTabGroups: windowTabGroupStore?.groups.isEmpty == false
        ) {
            start()
        } else {
            stop()
        }
    }

    nonisolated static func requiresEventTap(
        settings: WindowManagementSettings,
        hasWindowTabGroups: Bool
    ) -> Bool {
        settings.isDragToEdgeSnapEnabled ||
            settings.isWindowActionClickEnabled ||
            settings.isWindowShakeEnabled ||
            (settings.isWindowTabGroupsEnabled &&
                settings.isWindowTabGroupDragMergeEnabled) ||
            (settings.isWindowTabGroupsEnabled &&
                settings.showsWindowTabStrip &&
                hasWindowTabGroups)
    }

    func start() {
        guard pointerEventWorker == nil else {
            return
        }

        guard permissionChecker.isInputMonitoringTrusted(prompt: false) else {
            windowLayoutStore.lastError = L10n.string(
                "windows.windowGesture.permission.input",
                "Fenstergesten benötigen Eingabeüberwachung in den macOS-Datenschutzeinstellungen."
            )
            return
        }

        let mask = CGEventMask(1 << CGEventType.leftMouseDown.rawValue) |
            CGEventMask(1 << CGEventType.leftMouseDragged.rawValue) |
            CGEventMask(1 << CGEventType.leftMouseUp.rawValue) |
            CGEventMask(1 << CGEventType.flagsChanged.rawValue)

        let worker = InputEventTapWorker(
            eventsOfInterest: mask,
            diagnostics: inputDiagnostics,
            kind: .dragSnap,
            placement: .tailAppendEventTap
        ) { [weak self] type, event in
            self?.filterPointerEvent(type: type, event: event)
            return Unmanaged.passUnretained(event)
        }
        guard startDragEscapeMonitoring(), worker.start() else {
            stopDragEscapeMonitoring()
            windowLayoutStore.lastError = L10n.string(
                "windows.dragSnap.permission.tap",
                "Drag-to-Edge konnte die Mausüberwachung nicht starten. Prüfe die Eingabeüberwachung."
            )
            return
        }
        pointerEventWorker = worker
        Self.logger.info("Drag-to-edge snap event tap started")
    }

    func stop() {
        stopDragEscapeMonitoring()
        dragCompletionTask?.cancel()
        dragCompletionTask = nil
        interactiveHUDTargetPrewarmTask?.cancel()
        interactiveHUDTargetPrewarmTask = nil
        if isShakeHUDActive {
            WindowActionTargetPresentationRouter.shared.cancelInteractive()
        }
        overlayController.hide()
        pointerEventWorker?.stop()
        pointerEventWorker = nil
        pointerRelay.invalidate()
        dragStartLocation = nil
        dragDirectionTracker.reset()
        resetDragSnapActivation()
        snapActivationGate.beginGesture()
        dragStartVisibleFrame = nil
        pendingModifierTarget = nil
        pendingGestureTarget = nil
        pendingGestureUndoSnapshot = nil
        pendingDragTarget = nil
        shakeRecognizer.reset()
        isShakeHUDActive = false
        pendingGestureArmAttempted = false
        receivedGestureDrag = false
        resetWindowTabGroupMerge()
        cancelWindowTabGroupMergeSnapshot()
        windowTabGroupDragTracker?.cancelNativeDrag()
        isWindowTabStripGesture = false
        hasStartedWindowTabGroupNativeDrag = false
        eventTapState.reset()
        eventDeliveryQueue.reset()
    }

}
