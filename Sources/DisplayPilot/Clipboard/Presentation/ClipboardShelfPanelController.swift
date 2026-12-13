import AppKit
import Combine
import SwiftUI

@MainActor
final class ClipboardShelfPanelController {
    let store: ClipboardShelfStore
    let keepsVisibleDuringUIQA: Bool
    var panel: ClipboardShelfPanel?
    var contentTask: Task<Void, Never>?
    let focusRequests = ClipboardShelfFocusRequests()
    var panelResignTask: Task<Void, Never>?
    var hasInstalledContent = false
    var outsideClickMonitor: Any?
    var menuTrackingDepth = 0
    var deferredDeactivationDuringMenu = false
    var isClipboardDragActive = false
    var deferredDeactivationDuringDrag = false
    var cancellables: Set<AnyCancellable> = []

    init(store: ClipboardShelfStore, keepsVisibleDuringUIQA: Bool = false) {
        self.store = store
        self.keepsVisibleDuringUIQA = keepsVisibleDuringUIQA
        configureProtectedAuthenticationPresentation()
        store.$isPresented.removeDuplicates().sink { [weak self] presented in
            presented ? self?.show() : self?.hide()
        }.store(in: &cancellables)
        observeApplicationDeactivation()
        NotificationCenter.default.publisher(for: NSMenu.didBeginTrackingNotification)
            .receive(on: DispatchQueue.main)
            .sink { @Sendable [weak self] _ in
                Task { @MainActor [weak self] in self?.menuTrackingDidBegin() }
            }
            .store(in: &cancellables)
        NotificationCenter.default.publisher(for: NSMenu.didEndTrackingNotification)
            .receive(on: DispatchQueue.main)
            .sink { @Sendable [weak self] _ in
                Task { @MainActor [weak self] in self?.menuTrackingDidEnd() }
            }
            .store(in: &cancellables)
        NotificationCenter.default.publisher(for: .displayPilotClipboardDragDidBegin)
            .receive(on: DispatchQueue.main)
            .sink { @Sendable [weak self] _ in
                Task { @MainActor [weak self] in self?.clipboardDragDidBegin() }
            }
            .store(in: &cancellables)
        NotificationCenter.default.publisher(for: .displayPilotClipboardDragDidEnd)
            .receive(on: DispatchQueue.main)
            .sink { @Sendable [weak self] _ in
                Task { @MainActor [weak self] in self?.clipboardDragDidEnd() }
            }
            .store(in: &cancellables)
    }

    func warmUp() {
        let panel = existingOrCreatePanel()
        contentTask?.cancel()
        contentTask = nil
        installContentIfNeeded(in: panel)
        panel.contentView?.layoutSubtreeIfNeeded()
        panel.displayIfNeeded()
    }

    func show() {
        focusRequests.cancel()
        let interval = DisplayPilotPerformanceTracer.begin("Clipboard-Shelf", budgetMilliseconds: 150)
        defer { DisplayPilotPerformanceTracer.end(interval) }
        DisplayPilotPerformanceTracer.event("Clipboard-Panel-Show")
        let panel = existingOrCreatePanel()
        position(panel)
        panel.orderFrontRegardless()
        panel.makeKey()
        DisplayPilotPerformanceTracer.event("Clipboard-Panel-Ordered")
        installOutsideClickMonitor()
        scheduleContentIfNeeded(in: panel)
        scheduleKeyFocus(for: panel)
    }

    func hide() {
        focusRequests.cancel()
        panelResignTask?.cancel()
        panelResignTask = nil
        panel?.orderOut(nil)
        removeOutsideClickMonitor()
    }

    func existingOrCreatePanel() -> ClipboardShelfPanel {
        if let panel { return panel }
        let panel = ClipboardShelfPanel(
            contentRect: NSRect(
                x: 0,
                y: 0,
                width: 1_200,
                height: preferredHeight
            ),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = false
        panel.animationBehavior = .none
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.keyHandler = { [weak self] event in self?.handle(event) ?? false }
        panel.contentView = makeSkeletonView()
        focusRequests.observeResignation(of: panel)
        NotificationCenter.default.publisher(for: NSWindow.didResignKeyNotification, object: panel)
            .sink { [weak self] _ in
                self?.schedulePanelResignCheck()
            }
            .store(in: &cancellables)
        self.panel = panel
        return panel
    }

}
