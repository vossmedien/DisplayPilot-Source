import AppKit
import Combine
import SwiftUI

@MainActor
final class QuickPanelController {
    private let store: CommandPaletteStore
    private let settingsStore: DisplayPilotSettingsStore
    private let hotKeyStore: HotKeyStore
    private let runtimeAccessProvider: @MainActor () -> Bool
    private let outsideClickMonitor = PopoverOutsideClickMonitor()
    private let onWillShow: () -> Void
    private var panel: QuickPanel?
    private var moveObserver: AnyCancellable?
    private var previousApplication: NSRunningApplication?

    var onRequestTransientPresentation: (() -> Bool)?
    var onTransientDismissed: (() -> Void)?

    init(
        store: CommandPaletteStore,
        settingsStore: DisplayPilotSettingsStore,
        hotKeyStore: HotKeyStore,
        runtimeAccessProvider: @escaping @MainActor () -> Bool = { true },
        onWillShow: @escaping () -> Void = {}
    ) {
        self.store = store
        self.settingsStore = settingsStore
        self.hotKeyStore = hotKeyStore
        self.runtimeAccessProvider = runtimeAccessProvider
        self.onWillShow = onWillShow
    }

    func toggle() { panel?.isVisible == true ? hide(restoresPreviousFocus: true) : show() }

    func show() {
        guard runtimeAccessProvider(),
              settingsStore.settings.commandPalette.isQuickPanelEnabled,
              onRequestTransientPresentation?() != false
        else { return }
        previousApplication = NSWorkspace.shared.frontmostApplication.flatMap { application in
            application.processIdentifier == ProcessInfo.processInfo.processIdentifier ? nil : application
        }
        onWillShow()
        store.activate(targetApplication: previousApplication, loadsContextualProviders: false)
        let panel = existingOrCreatePanel()
        panel.contentView = NSHostingView(rootView: QuickPanelView(
            store: store,
            shortcut: hotKeyStore.quickPanelShortcut,
            onClose: { [weak self] in self?.hide(restoresPreviousFocus: false) }
        ))
        position(panel)
        NSApp.activate()
        panel.makeKeyAndOrderFront(nil)
        outsideClickMonitor.start(
            popoverWindow: { [weak panel] in panel },
            statusItemWindow: { nil }
        ) { [weak self] in self?.hide(restoresPreviousFocus: true) }
    }

    func hide(restoresPreviousFocus: Bool = false) {
        let wasVisible = panel?.isVisible == true
        outsideClickMonitor.stop()
        panel?.orderOut(nil)
        store.cancelConfirmation()
        store.deactivate()
        if restoresPreviousFocus { _ = previousApplication?.activate(options: []) }
        previousApplication = nil
        if wasVisible { onTransientDismissed?() }
    }

    private func existingOrCreatePanel() -> QuickPanel {
        if let panel { return panel }
        let panel = QuickPanel(
            contentRect: NSRect(x: 0, y: 0, width: 420, height: 500),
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
        panel.isMovableByWindowBackground = true
        moveObserver = NotificationCenter.default.publisher(for: NSWindow.didMoveNotification, object: panel)
            .sink { @Sendable [weak self, weak panel] _ in
                Task { @MainActor [weak self, weak panel] in
                    guard let self, let origin = panel?.frame.origin else { return }
                    settingsStore.updateCommandPaletteSettings {
                        $0.quickPanelOriginX = origin.x
                        $0.quickPanelOriginY = origin.y
                    }
                }
            }
        self.panel = panel
        return panel
    }

    private func position(_ panel: NSPanel) {
        let visibleFrames = NSScreen.screens.map(\.visibleFrame)
        let settings = settingsStore.settings.commandPalette
        if let x = settings.quickPanelOriginX,
           let y = settings.quickPanelOriginY {
            let proposed = NSRect(origin: CGPoint(x: x, y: y), size: panel.frame.size)
            if visibleFrames.contains(where: { $0.intersects(proposed) }) {
                panel.setFrameOrigin(proposed.origin)
                return
            }
        }
        let pointer = CGRect(origin: NSEvent.mouseLocation, size: CGSize(width: 1, height: 1))
        let screen = NSScreen.displayPilotBestScreen(for: pointer) ?? NSScreen.main ?? NSScreen.screens.first
        let visible = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1_200, height: 800)
        panel.setFrameOrigin(CGPoint(
            x: visible.maxX - panel.frame.width - 28,
            y: visible.maxY - panel.frame.height - 64
        ))
    }
}

private final class QuickPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}
