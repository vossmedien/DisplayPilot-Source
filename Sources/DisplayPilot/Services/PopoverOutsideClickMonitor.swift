import AppKit

@MainActor
final class PopoverOutsideClickMonitor {
    private var globalMouseMonitor: Any?
    private var localMouseMonitor: Any?
    private var mouseStateTimer: Timer?
    private var popoverWindowResignMonitor: NSObjectProtocol?
    private var applicationResignMonitor: NSObjectProtocol?
    private var workspaceActivationMonitor: NSObjectProtocol?
    private var isMonitoring = false
    private var hasRequestedClose = false

    func start(
        popoverWindow: @escaping @MainActor () -> NSWindow?,
        statusItemWindow: @escaping @MainActor () -> NSWindow?,
        onOutsideClick: @escaping @MainActor () -> Void
    ) {
        stop()
        isMonitoring = true
        hasRequestedClose = false
        globalMouseMonitor = NSEvent.addGlobalMonitorForEvents(
            matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown]
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.requestClose(onOutsideClick)
            }
        }
        localMouseMonitor = NSEvent.addLocalMonitorForEvents(
            matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown]
        ) { [weak self] event in
            let clickedWindowID = event.window.map(ObjectIdentifier.init)
            Task { @MainActor [weak self] in
                let popoverWindowID = popoverWindow().map(ObjectIdentifier.init)
                let statusItemWindowID = statusItemWindow().map(ObjectIdentifier.init)
                guard clickedWindowID != popoverWindowID,
                      clickedWindowID != statusItemWindowID
                else {
                    return
                }
                self?.requestClose(onOutsideClick)
            }
            return event
        }
        let timer = Timer(timeInterval: 1.0 / 60.0, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard NSEvent.pressedMouseButtons != 0,
                      Self.isOutside(
                        point: NSEvent.mouseLocation,
                        popoverFrame: popoverWindow()?.frame,
                        statusItemFrame: statusItemWindow()?.frame
                      )
                else {
                    return
                }
                self?.requestClose(onOutsideClick)
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        mouseStateTimer = timer
        if let window = popoverWindow() {
            popoverWindowResignMonitor = NotificationCenter.default.addObserver(
                forName: NSWindow.didResignKeyNotification,
                object: window,
                queue: .main
            ) { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.requestClose(onOutsideClick)
                }
            }
        }
        applicationResignMonitor = NotificationCenter.default.addObserver(
            forName: NSApplication.didResignActiveNotification,
            object: NSApp,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.requestClose(onOutsideClick)
            }
        }
        workspaceActivationMonitor = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            guard let application = notification.userInfo?[NSWorkspace.applicationUserInfoKey]
                    as? NSRunningApplication,
                  application.processIdentifier != ProcessInfo.processInfo.processIdentifier
            else {
                return
            }
            Task { @MainActor [weak self] in
                self?.requestClose(onOutsideClick)
            }
        }
    }

    func stop() {
        isMonitoring = false
        if let globalMouseMonitor {
            NSEvent.removeMonitor(globalMouseMonitor)
            self.globalMouseMonitor = nil
        }
        if let localMouseMonitor {
            NSEvent.removeMonitor(localMouseMonitor)
            self.localMouseMonitor = nil
        }
        mouseStateTimer?.invalidate()
        mouseStateTimer = nil
        if let popoverWindowResignMonitor {
            NotificationCenter.default.removeObserver(popoverWindowResignMonitor)
            self.popoverWindowResignMonitor = nil
        }
        if let applicationResignMonitor {
            NotificationCenter.default.removeObserver(applicationResignMonitor)
            self.applicationResignMonitor = nil
        }
        if let workspaceActivationMonitor {
            NSWorkspace.shared.notificationCenter.removeObserver(workspaceActivationMonitor)
            self.workspaceActivationMonitor = nil
        }
    }

    private func requestClose(_ onOutsideClick: @escaping @MainActor () -> Void) {
        guard isMonitoring, !hasRequestedClose else {
            return
        }
        hasRequestedClose = true
        onOutsideClick()
    }

    static func isOutside(
        point: CGPoint,
        popoverFrame: CGRect?,
        statusItemFrame: CGRect?
    ) -> Bool {
        guard let popoverFrame else {
            return false
        }
        return !popoverFrame.contains(point) && statusItemFrame?.contains(point) != true
    }
}
