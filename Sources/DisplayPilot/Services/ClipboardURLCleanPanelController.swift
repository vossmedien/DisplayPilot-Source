import AppKit
import Combine
import SwiftUI

@MainActor
final class ClipboardURLCleanPanelController {
    private let coordinator: ClipboardURLCleanCoordinator
    private let outsideClickMonitor = PopoverOutsideClickMonitor()
    private var panel: ClipboardURLCleanPanel?
    private var cancellables = Set<AnyCancellable>()

    var onRequestTransientPresentation: (() -> Bool)?
    var onTransientDismissed: (() -> Void)?

    init(coordinator: ClipboardURLCleanCoordinator) {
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
        panel.contentView = NSHostingView(rootView: ClipboardURLCleanPreviewView(coordinator: coordinator))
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

    private func existingOrCreatePanel() -> ClipboardURLCleanPanel {
        if let panel { return panel }
        let panel = ClipboardURLCleanPanel(
            contentRect: NSRect(x: 0, y: 0, width: 820, height: 480),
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
        let visible = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1_200, height: 800)
        let size = CGSize(width: min(820, visible.width - 32), height: min(480, visible.height - 48))
        panel.setFrame(NSRect(
            x: visible.midX - size.width / 2,
            y: visible.midY - size.height / 2,
            width: size.width,
            height: size.height
        ), display: true)
    }
}

private final class ClipboardURLCleanPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}
