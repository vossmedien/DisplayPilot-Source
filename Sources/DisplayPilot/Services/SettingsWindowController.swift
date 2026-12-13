import AppKit
import SwiftUI

@MainActor
final class SettingsWindowController: NSObject, NSWindowDelegate {
    private let container: AppContainer
    private var window: NSWindow?

    init(container: AppContainer) {
        self.container = container
        super.init()
    }

    var isWindowLoaded: Bool { window != nil }

    func show(section: SettingsSection? = nil) {
        if let application = NSWorkspace.shared.frontmostApplication,
           application.processIdentifier != ProcessInfo.processInfo.processIdentifier {
            container.extensionPlatformStore.screenshotSessionController
                .prepareTargetApplication(application)
            container.windowLayoutStore.prepareFocusedApplication(application)
        }
        let createdWindow = window == nil
        if createdWindow {
            window = makeWindow(initialSection: section)
        }

        window?.center()
        window?.makeKeyAndOrderFront(nil)
        window?.orderFrontRegardless()
        NSApp.activate(ignoringOtherApps: true)
        if let section, !createdWindow {
            NotificationCenter.default.post(
                name: .displayPilotSelectSettingsSection,
                object: section.rawValue
            )
        }
    }

    func close() {
        window?.close()
    }

    func windowWillClose(_ notification: Notification) {
        guard let closingWindow = notification.object as? NSWindow,
              closingWindow === window else { return }
        closingWindow.contentViewController = nil
        closingWindow.delegate = nil
        window = nil
        container.windowLayoutStore.clearFocusedApplication()
    }

    private func makeWindow(initialSection: SettingsSection?) -> NSWindow {
        let hostingController = NSHostingController(
            rootView: SettingsView(container: container, initialSection: initialSection)
        )
        let window = NSWindow(contentViewController: hostingController)
        window.title = L10n.string("settings.title", "DisplayPilot Einstellungen")
        window.styleMask = [.titled, .closable, .miniaturizable, .resizable]
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.setContentSize(NSSize(width: 940, height: 720))
        window.minSize = NSSize(width: 840, height: 560)
        return window
    }
}

extension Notification.Name {
    static let displayPilotSelectSettingsSection = Notification.Name("displayPilot.selectSettingsSection")
}
