import AppKit
import SwiftUI

@MainActor
final class CommandPalettePanelController {
    private let store: CommandPaletteStore
    private let hotKeyStore: HotKeyStore
    private let outsideClickMonitor = PopoverOutsideClickMonitor()
    private var escapeMonitor: Any?
    private var panel: CommandPalettePanel?
    private let onWillShow: () -> Void
    private var previousApplication: NSRunningApplication?

    var onRequestTransientPresentation: (() -> Bool)?
    var onTransientDismissed: (() -> Void)?

    init(store: CommandPaletteStore, hotKeyStore: HotKeyStore, onWillShow: @escaping () -> Void = {}) {
        self.store = store
        self.hotKeyStore = hotKeyStore
        self.onWillShow = onWillShow
    }

    func toggle() { panel?.isVisible == true ? hide(restoresPreviousFocus: true) : show() }

    func show() {
        guard onRequestTransientPresentation?() != false else { return }
        previousApplication = NSWorkspace.shared.frontmostApplication.flatMap { application in
            application.processIdentifier == ProcessInfo.processInfo.processIdentifier ? nil : application
        }
        onWillShow()
        store.activate(targetApplication: previousApplication)
        let panel = existingOrCreatePanel()
        panel.contentView = NSHostingView(rootView: CommandPaletteView(
            store: store,
            shortcut: hotKeyStore.commandPaletteShortcut,
            onClose: { [weak self] in self?.hide(restoresPreviousFocus: false) },
            onCancel: { [weak self] in self?.hide(restoresPreviousFocus: true) }
        ))
        position(panel)
        NSApp.activate()
        panel.makeKeyAndOrderFront(nil)
        installDismissMonitors(for: panel)
    }

    func hide(restoresPreviousFocus: Bool = false) {
        let wasVisible = panel?.isVisible == true
        outsideClickMonitor.stop()
        removeEscapeMonitor()
        panel?.orderOut(nil)
        store.cancelConfirmation()
        store.deactivate()
        if restoresPreviousFocus { _ = previousApplication?.activate(options: []) }
        previousApplication = nil
        if wasVisible { onTransientDismissed?() }
    }

    private func existingOrCreatePanel() -> CommandPalettePanel {
        if let panel { return panel }
        let panel = CommandPalettePanel(
            contentRect: NSRect(x: 0, y: 0, width: 660, height: 520),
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
        let size = CGSize(width: min(660, visible.width - 32), height: min(520, visible.height - 48))
        panel.setFrame(NSRect(
            x: visible.midX - size.width / 2,
            y: visible.maxY - size.height - min(96, visible.height * 0.12),
            width: size.width,
            height: size.height
        ), display: true)
    }

    private func installDismissMonitors(for panel: NSPanel) {
        outsideClickMonitor.start(popoverWindow: { [weak panel] in panel }, statusItemWindow: { nil }) { [weak self] in
            self?.hide(restoresPreviousFocus: true)
        }
        removeEscapeMonitor()
        escapeMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard event.keyCode == 53 else { return event }
            Task { @MainActor [weak self] in self?.hide(restoresPreviousFocus: true) }
            return nil
        }
    }

    private func removeEscapeMonitor() {
        if let escapeMonitor { NSEvent.removeMonitor(escapeMonitor); self.escapeMonitor = nil }
    }
}

private final class CommandPalettePanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}
