import AppKit
import Combine
import QuartzCore
import SwiftUI

@MainActor
final class WindowSwitcherPanelController {
    private let store: WindowSwitcherStore
    private var panel: WindowSwitcherPanel?
    private var hostingView: NSHostingView<WindowSwitcherOverlayView>?
    private var cancellables: Set<AnyCancellable> = []
    private var resizeGeneration = 0

    init(store: WindowSwitcherStore = .shared) {
        self.store = store

        store.$isPresented
            .removeDuplicates()
            .sink { [weak self] isPresented in
                if isPresented {
                    self?.show()
                } else {
                    self?.hide()
                }
            }
            .store(in: &cancellables)

        store.presentationStore.$state
            .map(PanelLayoutSignature.init(state:))
            .removeDuplicates()
            .dropFirst()
            .sink { [weak self] signature in
                self?.resizeIfPresented(using: signature)
            }
            .store(in: &cancellables)
    }

    func warmUp() {
        _ = existingOrCreatePanel()
        store.warmUpItems()
    }

    func show() {
        let panel = existingOrCreatePanel()
        position(
            panel,
            using: PanelLayoutSignature(state: store.presentationStore.state),
            animated: false
        )
        panel.orderFrontRegardless()
        WindowSwitcherPerformanceTracer.event("Panel ordered")
        DisplayPilotPerformanceTracer.endWindowSwitcherPresentation()
    }

    func hide() {
        panel?.orderOut(nil)
    }

    private func existingOrCreatePanel() -> WindowSwitcherPanel {
        if let panel {
            return panel
        }

        let panel = WindowSwitcherPanel(
            contentRect: NSRect(x: 0, y: 0, width: 780, height: 420),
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
        panel.animationBehavior = .none
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        let hostingView = NSHostingView(rootView: WindowSwitcherOverlayView(store: store))
        hostingView.sizingOptions = []
        panel.contentView = hostingView
        self.hostingView = hostingView
        self.panel = panel
        return panel
    }

    private func resizeIfPresented(using signature: PanelLayoutSignature) {
        guard store.isPresented, let panel else {
            return
        }

        position(panel, using: signature, animated: true)
    }

    private func position(
        _ panel: NSPanel,
        using signature: PanelLayoutSignature,
        animated: Bool
    ) {
        let mouseFrame = CGRect(origin: NSEvent.mouseLocation, size: CGSize(width: 1, height: 1))
        let screen = NSScreen.displayPilotBestScreen(for: mouseFrame) ?? NSScreen.main ?? NSScreen.screens.first
        let visibleFrame = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1200, height: 800)
        let size = signature.preferredPanelSize(for: visibleFrame)
        let origin = CGPoint(
            x: visibleFrame.midX - size.width / 2,
            y: visibleFrame.midY - size.height / 2
        )
        let targetFrame = NSRect(origin: origin, size: size)
        guard panel.frame != targetFrame else {
            return
        }

        resizeGeneration += 1
        let generation = resizeGeneration
        let shouldAnimate = animated &&
            panel.isVisible &&
            !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        if shouldAnimate {
            panel.contentMinSize = .zero
            panel.contentMaxSize = NSSize(
                width: CGFloat.greatestFiniteMagnitude,
                height: CGFloat.greatestFiniteMagnitude
            )
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.14
                context.timingFunction = CAMediaTimingFunction(name: .easeOut)
                panel.animator().setFrame(targetFrame, display: true)
            } completionHandler: { [weak self, weak panel] in
                Task { @MainActor in
                    guard let self, let panel, self.resizeGeneration == generation else {
                        return
                    }
                    panel.contentMinSize = size
                    panel.contentMaxSize = size
                }
            }
            return
        }

        if panel.contentMinSize != size || panel.contentMaxSize != size {
            panel.contentMinSize = size
            panel.contentMaxSize = size
        }
        panel.setFrame(targetFrame, display: panel.isVisible)
    }
}

private struct PanelLayoutSignature: Equatable {
    let settings: WindowSwitcherSettings
    let layoutItemCount: Int
    let searchQuery: String
    let itemFrames: [CGRect?]
    let isInitialLoading: Bool

    init(state: WindowSwitcherPresentationState) {
        settings = state.settings
        layoutItemCount = state.layoutItemCount
        searchQuery = state.searchQuery
        itemFrames = state.items.map(\.layoutFrame)
        isInitialLoading = state.isLoading && state.items.isEmpty
    }

    func preferredPanelSize(for visibleFrame: CGRect) -> CGSize {
        WindowSwitcherPanelLayout(
            settings: settings,
            itemCount: layoutItemCount,
            thumbnailItemFrames: itemFrames,
            isInitialLoading: isInitialLoading,
            hasSearchQuery: !searchQuery.isEmpty
        )
        .preferredPanelSize(for: visibleFrame)
    }
}

private final class WindowSwitcherPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}
