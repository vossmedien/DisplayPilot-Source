import AppKit
import Combine
import SwiftUI

@MainActor
final class SmartPastePanelController {
    private let coordinator: SmartPasteCoordinator
    private let outsideClickMonitor = PopoverOutsideClickMonitor()
    private var panel: SmartPastePanel?
    private var cancellables = Set<AnyCancellable>()

    var onRequestTransientPresentation: (() -> Bool)?
    var onTransientDismissed: (() -> Void)?

    init(coordinator: SmartPasteCoordinator) {
        self.coordinator = coordinator
        coordinator.$isPresented.removeDuplicates().sink { [weak self] isPresented in
            isPresented ? self?.show() : self?.hide(cancelCoordinator: false)
        }.store(in: &cancellables)
    }

    func show() {
        guard onRequestTransientPresentation?() != false else {
            coordinator.cancel()
            return
        }
        let panel = existingOrCreatePanel()
        panel.contentView = NSHostingView(rootView: SmartPastePreviewView(coordinator: coordinator))
        position(panel)
        NSApp.activate()
        panel.makeKeyAndOrderFront(nil)
        outsideClickMonitor.start(
            popoverWindow: { [weak panel] in panel },
            statusItemWindow: { nil }
        ) { [weak self] in self?.hide(cancelCoordinator: true) }
    }

    func hide(cancelCoordinator: Bool = true) {
        let wasVisible = panel?.isVisible == true
        outsideClickMonitor.stop()
        panel?.orderOut(nil)
        if cancelCoordinator { coordinator.cancel() }
        if wasVisible { onTransientDismissed?() }
    }

    private func existingOrCreatePanel() -> SmartPastePanel {
        if let panel { return panel }
        let panel = SmartPastePanel(
            contentRect: NSRect(x: 0, y: 0, width: 920, height: 620),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isFloatingPanel = true
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        self.panel = panel
        return panel
    }

    private func position(_ panel: NSPanel) {
        let pointer = CGRect(origin: NSEvent.mouseLocation, size: CGSize(width: 1, height: 1))
        let screen = NSScreen.displayPilotBestScreen(for: pointer) ?? NSScreen.main ?? NSScreen.screens.first
        let visible = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1200, height: 800)
        let size = CGSize(width: min(920, visible.width - 32), height: min(620, visible.height - 48))
        panel.setFrame(NSRect(
            x: visible.midX - size.width / 2,
            y: visible.midY - size.height / 2,
            width: size.width,
            height: size.height
        ), display: true)
    }
}

private final class SmartPastePanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}
