import AppKit
import CoreGraphics

@MainActor
final class WindowTabGroupCoordinator: WindowTabGroupNativeDragTracking {
    struct NativeDragSession {
        let windowID: CGWindowID
        let initialPointerLocation: CGPoint
        let initialWindowFrame: CGRect
        let startedAt: TimeInterval
        var previewWindowFrame: CGRect
        var inputSampleCount: Int
        var panelFrameUpdateCount: Int
    }

    let store: WindowTabGroupStore
    let observationService: any WindowTabGroupObserving
    let panelController: WindowTabStripPanelController
    let passivePanels: WindowTabStripPassivePanels
    let onRuntimeDemandChanged: () -> Void
    var workspaceObservers: [NSObjectProtocol] = []
    var refreshTask: Task<Void, Never>?
    var geometryTrackingTask: Task<Void, Never>?
    var geometryTrackingStartedAt: TimeInterval?
    var geometryTrackingWindowID: CGWindowID?
    var geometryLastObservedFrame: CGRect?
    var geometryEventSampleCount = 0
    var geometryPanelFrameUpdateCount = 0
    var ignoresGeometryEventsUntil: TimeInterval = 0
    var nativeDragSession: NativeDragSession?
    var nativeDragSettleTask: Task<Void, Never>?
    var isStarted = false
    var lastNativeDragPerformance: WindowTabGroupDragPerformance?
    var lastGeometryPerformance: WindowTabGroupGeometryPerformance?

    static let geometrySettleDelay = Duration.milliseconds(120)
    static let settledWriteSuppressionInterval: TimeInterval = 0.16
    static let nativeDragSettleDelay = Duration.milliseconds(80)

    var isTabStripVisible: Bool { panelController.isVisible }
    var isTabStripTrackingGeometry: Bool { panelController.isTrackingGeometry }
    var tabStripFrame: CGRect? { panelController.visibleFrame }

    init(
        store: WindowTabGroupStore,
        observationService: any WindowTabGroupObserving = WindowTabGroupObservationService(),
        panelController: WindowTabStripPanelController? = nil,
        onOpenSettings: @escaping () -> Void = {},
        onRuntimeDemandChanged: @escaping () -> Void = {}
    ) {
        self.store = store
        self.observationService = observationService
        self.onRuntimeDemandChanged = onRuntimeDemandChanged
        self.panelController = panelController ?? WindowTabStripPanelController(
            store: store,
            onOpenSettings: onOpenSettings
        )
        self.passivePanels = WindowTabStripPassivePanels(
            store: store,
            onOpenSettings: onOpenSettings
        )
        self.observationService.onEvent = { [weak self] event in
            self?.handle(event)
        }
    }

    func reconcileConfiguration() {
        guard store.isEnabled,
              store.windowService.hasAccessibilityPermission
        else {
            stop(revealsWindows: !store.isEnabled)
            return
        }
        start()
        reconcileObservers()
        store.reloadFromSettings()
        store.setRuntimeActive(true)
        panelController.refresh()
    }

    func start() {
        guard !isStarted else { return }
        isStarted = true
        let center = NSWorkspace.shared.notificationCenter
        workspaceObservers = [
            NSWorkspace.didActivateApplicationNotification,
            NSWorkspace.didLaunchApplicationNotification,
            NSWorkspace.didTerminateApplicationNotification
        ].map { notification in
            center.addObserver(forName: notification, object: nil, queue: .main) { [weak self] _ in
                DispatchQueue.main.async { [weak self] in
                    self?.reconcileObservers()
                    self?.scheduleRefresh(delay: .milliseconds(60))
                }
            }
        }
        // The coordinator can already be running when the first group is
        // created. App lifecycle notifications do not fire in that case, so
        // waiting for an application launch leaves the new windows without AX
        // move/resize observers. Bind observer membership directly to the
        // persisted group membership instead.
        store.onObservedApplicationsChanged = { [weak self] in
            self?.reconcileObservers()
            self?.onRuntimeDemandChanged()
        }
        reconcileObservers()
        panelController.start()
        passivePanels.start()
    }

    func stop(revealsWindows: Bool = false) {
        refreshTask?.cancel()
        refreshTask = nil
        geometryTrackingTask?.cancel()
        geometryTrackingTask = nil
        nativeDragSettleTask?.cancel()
        nativeDragSettleTask = nil
        nativeDragSession = nil
        resetGeometryTrackingState()
        ignoresGeometryEventsUntil = 0
        store.onObservedApplicationsChanged = nil
        observationService.stop()
        let center = NSWorkspace.shared.notificationCenter
        workspaceObservers.forEach(center.removeObserver)
        workspaceObservers = []
        panelController.stop()
        passivePanels.stop()
        store.stopRuntime(revealsWindows: revealsWindows)
        isStarted = false
    }

    func refreshForDisplayChange() {
        guard isStarted else { return }
        store.captureActiveFrameIfStable()
        panelController.refresh()
        passivePanels.refreshAll()
    }

    func reconcileObservers() {
        let pids = store.windowService.runningProcessIdentifiers(
            for: store.observedBundleIdentifiers
        )
        observationService.reconcile(processIdentifiers: pids)
    }
}
