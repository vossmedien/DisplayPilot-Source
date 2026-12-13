import AppKit
import Foundation

enum FinderCutPasteSecurityInvalidation: Sendable {
    case applicationSwitch
    case screenLock
    case sleep
    case sessionInactive
    case termination
}

protocol FinderCutPasteLifecycleMonitoring: AnyObject, Sendable {
    @MainActor
    func start(
        invalidationHandler: @escaping @MainActor @Sendable (
            FinderCutPasteSecurityInvalidation
        ) -> Void
    )
    @MainActor
    func stop()
}

final class NativeFinderCutPasteLifecycleMonitor:
    FinderCutPasteLifecycleMonitoring,
    @unchecked Sendable
{
    private var workspaceObservers: [NSObjectProtocol] = []

    @MainActor
    func start(
        invalidationHandler: @escaping @MainActor @Sendable (
            FinderCutPasteSecurityInvalidation
        ) -> Void
    ) {
        guard workspaceObservers.isEmpty else { return }
        let workspaceCenter = NSWorkspace.shared.notificationCenter
        observe(
            center: workspaceCenter,
            name: NSWorkspace.didActivateApplicationNotification,
            reason: .applicationSwitch,
            handler: invalidationHandler,
            storage: &workspaceObservers
        )
    }

    @MainActor
    func stop() {
        remove(workspaceObservers, from: NSWorkspace.shared.notificationCenter)
        workspaceObservers.removeAll()
    }

    @MainActor
    private func observe(
        center: NotificationCenter,
        name: Notification.Name,
        reason: FinderCutPasteSecurityInvalidation,
        handler: @escaping @MainActor @Sendable (FinderCutPasteSecurityInvalidation) -> Void,
        storage: inout [NSObjectProtocol]
    ) {
        let observer = center.addObserver(forName: name, object: nil, queue: .main) { _ in
            Task { @MainActor in handler(reason) }
        }
        storage.append(observer)
    }

    @MainActor
    private func remove(_ observers: [NSObjectProtocol], from center: NotificationCenter) {
        observers.forEach(center.removeObserver)
    }
}
