import AppKit
import SwiftUI

@MainActor
final class FeatureSetupWindowController: NSObject, NSWindowDelegate {
    private let container: AppContainer
    private var window: NSWindow?
    private var store: FeatureSetupStore?
    private var hasPresentedAutomatically = false

    init(container: AppContainer) {
        self.container = container
        super.init()
    }

    var isWindowLoaded: Bool { window != nil }

    func showIfNeeded() {
        guard !hasPresentedAutomatically,
              let progress = container.settingsStore.settings.featureSetup,
              progress.automaticallyPresents, !progress.isCompleted,
              container.commercialStateStore.allowsApplicationRuntime
        else { return }
        hasPresentedAutomatically = true
        show()
    }

    func show() {
        if window == nil {
            let store = FeatureSetupStore(settingsStore: container.settingsStore, commercialStore: container.commercialStateStore)
            self.store = store
            let root = FeatureSetupView(
                store: store, permissionStore: container.permissionStore,
                commercialStore: container.commercialStateStore,
                inputSwitchStore: container.inputSwitchStore,
                onClose: { [weak self] in self?.close() },
                onOpenSettings: { [weak self] section in
                    self?.container.settingsWindowController.show(section: section)
                }
            )
            let hosting = NSHostingController(rootView: root)
            hosting.sizingOptions = []
            let window = NSWindow(contentViewController: hosting)
            window.title = L10n.string("onboarding.window.title", "DisplayPilot einrichten")
            window.styleMask = [.titled, .closable, .miniaturizable, .resizable]
            window.isReleasedWhenClosed = false
            window.delegate = self
            window.setContentSize(NSSize(width: 1000, height: 760))
            window.minSize = NSSize(width: 840, height: 650)
            self.window = window
            window.center()
        }
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func close() { window?.close() }

    func windowWillClose(_ notification: Notification) {
        guard let closing = notification.object as? NSWindow, closing === window else { return }
        store?.saveForLater()
        closing.contentViewController = nil
        closing.delegate = nil
        window = nil
        store = nil
    }
}
