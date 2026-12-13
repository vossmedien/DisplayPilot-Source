import AppKit

@MainActor
final class WindowDragSnapOverlayController {
    enum Mode: Equatable {
        case hidden
        case snap(WindowDragSnapTarget)
        case merge(
            windowID: CGWindowID,
            processIdentifier: pid_t,
            frame: CGRect,
            applicationName: String,
            bundleIdentifier: String,
            isReady: Bool
        )
    }

    var panel: WindowDragSnapPreviewPanel?
    var contentView: WindowDragSnapPreviewContentView?
    var mode: Mode = .hidden

    func show(target: WindowDragSnapTarget) {
        let panel = existingOrCreatePanel()
        let nextMode = Mode.snap(target)
        if mode != nextMode {
            contentView?.showSnap(title: target.title)
            panel.hasShadow = false
        }
        if !WindowRecoveryService.framesMatch(panel.frame, target.previewFrame, tolerance: 0.5) {
            panel.setFrame(target.previewFrame, display: true)
        }
        if !panel.isVisible {
            panel.orderFrontRegardless()
        }
        mode = nextMode
    }

    func showMerge(destination: WindowActionTarget, isReady: Bool) {
        let panel = existingOrCreatePanel()
        let indicatorFrame = WindowDragSnapOverlayLayout.mergeIndicatorFrame(
            destinationFrame: destination.frameFingerprint,
            applicationName: destination.applicationName,
            isReady: isReady
        )
        let nextMode = Mode.merge(
            windowID: destination.windowID,
            processIdentifier: destination.processIdentifier,
            frame: indicatorFrame,
            applicationName: destination.applicationName,
            bundleIdentifier: destination.bundleIdentifier,
            isReady: isReady
        )
        if mode != nextMode {
            contentView?.showMerge(
                applicationName: destination.applicationName,
                bundleIdentifier: destination.bundleIdentifier,
                isReady: isReady
            )
            panel.hasShadow = true
        }
        if !WindowRecoveryService.framesMatch(
            panel.frame,
            indicatorFrame,
            tolerance: 0.5
        ) {
            panel.setFrame(indicatorFrame, display: true)
        }
        if !panel.isVisible {
            panel.orderFrontRegardless()
        }
        mode = nextMode
    }

    func hide() {
        guard mode != .hidden || panel?.isVisible == true else { return }
        mode = .hidden
        if panel?.isVisible == true {
            panel?.orderOut(nil)
        }
    }

    func hideSnap() {
        guard case .snap = mode else { return }
        hide()
    }

    func hideMerge() {
        guard case .merge = mode else { return }
        hide()
    }

    func existingOrCreatePanel() -> WindowDragSnapPreviewPanel {
        if let panel {
            return panel
        }

        let panel = WindowDragSnapPreviewPanel(
            contentRect: .zero,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isFloatingPanel = true
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        panel.backgroundColor = .clear
        panel.ignoresMouseEvents = true
        panel.isOpaque = false
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        let contentView = WindowDragSnapPreviewContentView()
        panel.contentView = contentView
        self.contentView = contentView
        self.panel = panel
        return panel
    }
}
