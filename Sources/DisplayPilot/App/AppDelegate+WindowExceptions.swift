import AppKit
import ApplicationServices

extension AppDelegate {
    /// Apply only temporary runtime restrictions. Never write back a pause as a user preference.
    func refreshWindowExceptions() {
        fullscreenCheck?.cancel()
        fullscreenCheck = nil
        guard allowsSessionSensitiveActions else { return }
        let options = container.settingsStore.settings.windowManagement.exceptions
        let app = NSWorkspace.shared.frontmostApplication
        let id = app?.bundleIdentifier
        let rule = options.rule(for: id)
        guard options.pauseInFullscreen, !rule.gaming, let pid = app?.processIdentifier,
              pid != ProcessInfo.processInfo.processIdentifier, AXIsProcessTrusted() else {
            applyWindowPause(rule, fullscreen: false)
            return
        }

        // Space transitions can notify before AX reports its new fullscreen flag.
        // Query outside the input loop, and discard results from older activations.
        fullscreenCheck = Task { [weak self] in
            for delay in [0, 450] {
                if delay > 0 { try? await Task.sleep(for: .milliseconds(delay)) }
                guard !Task.isCancelled else { return }
                let fullscreen = await Task.detached(priority: .userInitiated) {
                    Self.isNativeFullscreen(pid: pid)
                }.value
                guard !Task.isCancelled, self?.allowsSessionSensitiveActions == true,
                      NSWorkspace.shared.frontmostApplication?.processIdentifier == pid else { return }
                self?.applyWindowPause(options.rule(for: id, fullscreen: fullscreen), fullscreen: fullscreen)
            }
        }
    }

    private nonisolated static func isNativeFullscreen(pid: pid_t) -> Bool {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.12)
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(app, kAXFocusedWindowAttribute as CFString, &value) == .success,
              let window = AXTypeSafety.element(from: value) else { return false }
        AXUIElementSetMessagingTimeout(window, 0.12)
        return AXWindowHelpers.bool(window, attribute: "AXFullScreen")
    }

    private func applyWindowPause(_ rule: WindowAppRule, fullscreen: Bool) {
        let previous = foregroundPause
        guard previous != rule else { return }
        foregroundPause = rule
        guard previous.isActive || rule.isActive else { return }

        let settings = container.settingsStore.settings.windowManagement
        if previous.applying(to: settings) != rule.applying(to: settings) {
            windowDragSnapService?.stop()
            configureWindowDragSnap()
        }
        if previous.blocksShortcuts != rule.blocksShortcuts {
            let pause = rule.blocksShortcuts
            windowSwitcherCoordinator?.pausesAppShortcuts = pause
            clipboardShelfCoordinator?.pausesAppShortcuts = pause
            let extensions = container.extensionPlatformStore
            extensions.pausesAppShortcuts = pause
            extensions.configureHotKeys(reservedShortcuts: extensions.reservedShortcuts)
            configureHotKeys()
            configureAutomationHotKeys()
        }
        DiagnosticsEventStore.shared.recordActivity(
            !rule.isActive ? .resumed : (fullscreen ? .fullscreen : (rule.gaming ? .gaming : .exception))
        )
    }
}
