import AppKit
import Combine
import SwiftUI

@MainActor
final class RecorderHUDController {
    private let store: RecorderWorkspaceStore
    private var panel: NSPanel?
    private var stateCancellable: AnyCancellable?

    init(store: RecorderWorkspaceStore) {
        self.store = store
        stateCancellable = store.$sessionState
            .removeDuplicates()
            .sink { [weak self] state in
                self?.setVisible(state.isCapturing)
            }
    }

    func close() {
        panel?.orderOut(nil)
        panel?.contentViewController = nil
        panel = nil
    }

    private func setVisible(_ visible: Bool) {
        if visible {
            let panel = panel ?? makePanel()
            self.panel = panel
            position(panel)
            panel.orderFrontRegardless()
        } else {
            panel?.orderOut(nil)
        }
    }

    private func makePanel() -> NSPanel {
        let controller = NSHostingController(rootView: RecorderWorkspaceHUD(store: store).padding(10))
        controller.sizingOptions = [.preferredContentSize]
        let panel = NSPanel(contentViewController: controller)
        panel.identifier = NSUserInterfaceItemIdentifier("displaypilot-recorder-hud")
        panel.title = L10n.string("recorder.hud.title", "Aufnahmesteuerung")
        panel.styleMask = [.titled, .utilityWindow, .fullSizeContentView]
        panel.titleVisibility = .hidden
        panel.titlebarAppearsTransparent = true
        panel.isFloatingPanel = true
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = false
        panel.standardWindowButton(.closeButton)?.isHidden = true
        panel.standardWindowButton(.miniaturizeButton)?.isHidden = true
        panel.standardWindowButton(.zoomButton)?.isHidden = true
        return panel
    }

    private func position(_ panel: NSPanel) {
        guard let screen = NSScreen.main ?? NSScreen.screens.first else { return }
        panel.layoutIfNeeded()
        let size = panel.contentViewController?.view.fittingSize ?? NSSize(width: 520, height: 64)
        panel.setContentSize(size)
        panel.setFrameOrigin(NSPoint(
            x: screen.visibleFrame.midX - size.width / 2,
            y: screen.visibleFrame.maxY - size.height - 18
        ))
    }
}
