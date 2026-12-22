import AppKit
import Combine
import Foundation

@MainActor
protocol DarkDisplayCursorControlling: AnyObject {
    func updateDarkDisplayIDs(_ darkDisplayIDs: Set<UInt32>)
    func reconcile()
    func restoreImmediately()
}

@MainActor
protocol SystemCursorVisibilityControlling: AnyObject {
    @discardableResult
    func hideCursor(for displayID: UInt32) -> Bool
    @discardableResult
    func showCursor(for displayID: UInt32) -> Bool
}

@MainActor
protocol DarkDisplayCursorMonitoring: AnyObject {
    func start(onCursorMoved: @escaping @MainActor @Sendable () -> Void)
    func stop()
}

@MainActor
final class DarkDisplayCursorController: DarkDisplayCursorControlling {
    private(set) var darkDisplayIDs: Set<UInt32> = []
    private(set) var hiddenDisplayID: UInt32?
    private var isMonitoring = false

    private let cursorDisplayResolver: CursorDisplayResolving
    private let cursorVisibility: SystemCursorVisibilityControlling
    private let monitor: DarkDisplayCursorMonitoring
    private var lifecycleObservations = Set<AnyCancellable>()

    var isCursorHidden: Bool { hiddenDisplayID != nil }

    init(
        cursorDisplayResolver: CursorDisplayResolving = CursorDisplayResolver(),
        cursorVisibility: SystemCursorVisibilityControlling = LiveSystemCursorVisibilityController(),
        monitor: DarkDisplayCursorMonitoring = AppKitDarkDisplayCursorMonitor(),
        notificationCenter: NotificationCenter = .default,
        workspaceNotificationCenter: NotificationCenter = NSWorkspace.shared.notificationCenter
    ) {
        self.cursorDisplayResolver = cursorDisplayResolver
        self.cursorVisibility = cursorVisibility
        self.monitor = monitor
        let restore: @Sendable (Notification) -> Void = { [weak self] _ in
            if Thread.isMainThread {
                MainActor.assumeIsolated { self?.restoreImmediately() }
            } else {
                Task { @MainActor [weak self] in self?.restoreImmediately() }
            }
        }
        notificationCenter.publisher(for: NSApplication.willTerminateNotification)
            .sink(receiveValue: restore).store(in: &lifecycleObservations)
        workspaceNotificationCenter.publisher(for: NSWorkspace.willSleepNotification)
            .sink(receiveValue: restore).store(in: &lifecycleObservations)
        workspaceNotificationCenter.publisher(for: NSWorkspace.sessionDidResignActiveNotification)
            .sink(receiveValue: restore).store(in: &lifecycleObservations)
    }

    func updateDarkDisplayIDs(_ nextDarkDisplayIDs: Set<UInt32>) {
        darkDisplayIDs = nextDarkDisplayIDs
        guard !darkDisplayIDs.isEmpty else {
            stopMonitoring()
            showIfHidden()
            return
        }
        startMonitoringIfNeeded()
        reconcile()
    }

    func reconcile() {
        guard !darkDisplayIDs.isEmpty else {
            stopMonitoring()
            showIfHidden()
            return
        }
        if let displayID = cursorDisplayResolver.displayIDUnderCursor(),
           darkDisplayIDs.contains(displayID) {
            hideIfNeeded(on: displayID)
        } else {
            showIfHidden()
        }
    }

    func restoreImmediately() {
        darkDisplayIDs.removeAll()
        stopMonitoring()
        showIfHidden()
    }

    private func startMonitoringIfNeeded() {
        guard !isMonitoring else { return }
        isMonitoring = true
        monitor.start { [weak self] in self?.reconcile() }
    }

    private func stopMonitoring() {
        guard isMonitoring else { return }
        isMonitoring = false
        monitor.stop()
    }

    private func hideIfNeeded(on displayID: UInt32) {
        if hiddenDisplayID != nil {
            hiddenDisplayID = displayID
            return
        }
        if cursorVisibility.hideCursor(for: displayID) {
            hiddenDisplayID = displayID
        }
    }

    private func showIfHidden() {
        guard let displayID = hiddenDisplayID else { return }
        hiddenDisplayID = nil
        _ = cursorVisibility.showCursor(for: displayID)
    }
}
