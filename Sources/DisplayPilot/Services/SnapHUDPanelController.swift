import AppKit
import SwiftUI

@MainActor
final class SnapHUDPanelController {
    enum Metrics {
        static let width: CGFloat = 430
        static let singleDisplayHeight: CGFloat = 300
        static let permissionHeight: CGFloat = 58
        static let windowInset: CGFloat = 16
        static let titleBarInset: CGFloat = 44
    }

    let windowLayoutStore: WindowLayoutStore
    let windowTabGroupStore: WindowTabGroupStore
    private let hotKeyStore: HotKeyStore
    let onOpenSettings: () -> Void
    let outsideClickMonitor = PopoverOutsideClickMonitor()
    var escapeMonitor: Any?
    var interactiveEscapeMonitor: Any?
    var interactivePresentationGeneration: UInt64 = 0
    var panel: SnapHUDPanel?
    let interactiveSession = WindowInteractiveHUDSession()
    var interactiveHostingView: NSHostingView<WindowInteractiveSnapHUD>?
    var didWarmUpInteractiveHUD = false
    var interactiveTarget: WindowActionTarget?
    var interactiveService: WindowRecoveryService?
    var interactiveDisplayItems: [WindowDisplayTransferItem] = []
    var interactiveSpaceItems: [WindowSpaceTransferItem] = []
    var interactiveCompletionTask: Task<Void, Never>?
    var interactiveKeyboardPreviousApplication: NSRunningApplication?
    var targetActionTask: Task<Void, Never>?

    var onRequestTransientPresentation: (() -> Bool)?
    var onTransientDismissed: (() -> Void)?
    init(
        windowLayoutStore: WindowLayoutStore = .shared,
        windowTabGroupStore: WindowTabGroupStore,
        hotKeyStore: HotKeyStore = .shared,
        onOpenSettings: @escaping () -> Void = {}
    ) {
        self.windowLayoutStore = windowLayoutStore
        self.windowTabGroupStore = windowTabGroupStore
        self.hotKeyStore = hotKeyStore
        self.onOpenSettings = onOpenSettings
        WindowActionTargetPresentationRouter.shared.register(self)
    }
    func toggle() {
        panel?.isVisible == true ? hide() : show()
    }

    func show() {
        guard onRequestTransientPresentation?() != false else { return }

        windowLayoutStore.clearStatus()
        windowLayoutStore.prepareFocusedApplication(NSWorkspace.shared.frontmostApplication)
        let targetFrame = windowLayoutStore.focusedWindowFrame()
        let displayItems = makeDisplayItems(targetFrame: targetFrame)
        let panel = existingOrCreatePanel()
        endInteractiveSession()
        panel.ignoresMouseEvents = false

        panel.contentView = NSHostingView(rootView: SnapHUDView(
            windowLayoutStore: windowLayoutStore,
            displayItems: displayItems,
            shortcut: hotKeyStore.snapHUDShortcut,
            tabGroupContext: windowTabGroupStore.windowService.focusedTarget().map(makeWindowTabGroupContext),
            onMoveToDisplay: { [weak self] item in
                self?.moveFocusedWindow(to: item)
            },
            onOpenSettings: { [weak self] in
                self?.openSettings()
            },
            onClose: { [weak self] in
                self?.hide()
            }
        ))
        position(panel, targetFrame: targetFrame)
        panel.makeKeyAndOrderFront(nil)
        installDismissMonitors(for: panel)
    }

    func show(target requestedTarget: WindowActionTarget, anchorPoint: CGPoint? = nil) {
        guard onRequestTransientPresentation?() != false else { return }
        guard let service = windowLayoutStore.service as? WindowRecoveryService,
              let target = service.revalidatedTarget(requestedTarget)
        else {
            windowLayoutStore.lastError = WindowRecoveryError.targetIdentityChanged.localizedDescription
            return
        }

        windowLayoutStore.clearStatus()
        windowLayoutStore.clearFocusedApplication()
        let targetFrame = service.windowFrame(for: target) ?? target.frameFingerprint
        let displayItems = makeDisplayItems(targetFrame: targetFrame)
        let spaceItems = service.windowSpaceTargets(for: target)
        let panel = existingOrCreatePanel()
        endInteractiveSession()
        panel.ignoresMouseEvents = false
        panel.contentView = NSHostingView(rootView: SnapHUDView(
            windowLayoutStore: windowLayoutStore,
            displayItems: displayItems,
            shortcut: hotKeyStore.snapHUDShortcut,
            target: target,
            targetSpaceItems: spaceItems,
            canUndoTarget: service.canUndoWindowChange(for: target),
            tabGroupContext: makeWindowTabGroupContext(for: target),
            onMoveToDisplay: { [weak self] item in
                self?.moveWindow(target, to: item, using: service)
            },
            onMoveToSpace: { [weak self] item in
                self?.moveWindow(target, to: item, using: service)
            },
            onSnapTarget: { [weak self] action in
                self?.snapWindow(target, action: action, using: service)
            },
            onUndoTarget: { [weak self] in
                self?.undoWindow(target, using: service)
            },
            onApplyTargetPreset: { [weak self] preset in
                self?.applyPreset(preset, to: target, using: service)
            },
            onCaptureTargetPreset: { [weak self] in
                self?.capturePreset(for: target, using: service)
            },
            onApplyTargetState: { [weak self] action in
                self?.applyTargetState(action, to: target, using: service)
            },
            onOpenSettings: { [weak self] in
                self?.openSettings()
            },
            onClose: { [weak self] in
                self?.hide()
            }
        ))

        position(panel, targetFrame: targetFrame, anchorPoint: anchorPoint)
        panel.makeKeyAndOrderFront(nil)
        installDismissMonitors(for: panel)
    }

    func hide() {
        let wasVisible = panel?.isVisible == true
        interactiveCompletionTask?.cancel()
        interactiveCompletionTask = nil
        targetActionTask?.cancel()
        targetActionTask = nil
        outsideClickMonitor.stop()
        removeEscapeMonitor()
        if dismissInteractivePanelIfNeeded() {
            windowLayoutStore.clearFocusedApplication()
            if wasVisible { onTransientDismissed?() }
            return
        }
        panel?.ignoresMouseEvents = false
        panel?.orderOut(nil)
        panel?.alphaValue = 1
        endInteractiveSession()
        windowLayoutStore.clearFocusedApplication()
        if wasVisible {
            onTransientDismissed?()
        }
    }

}

@MainActor
final class WindowActionTargetPresentationRouter {
    static let shared = WindowActionTargetPresentationRouter()
    private weak var controller: SnapHUDPanelController?

    func register(_ controller: SnapHUDPanelController) {
        self.controller = controller
    }

    func show(target: WindowActionTarget, anchorPoint: CGPoint?) {
        controller?.show(target: target, anchorPoint: anchorPoint)
    }

    @discardableResult
    func showInteractive(target: WindowActionTarget, anchorPoint: CGPoint) -> Bool {
        controller?.showInteractive(target: target, anchorPoint: anchorPoint) ?? false
    }

    @discardableResult
    func showInteractive(
        resolvedTarget: ResolvedWindowActionTarget,
        anchorPoint: CGPoint
    ) -> Bool {
        controller?.showInteractive(
            resolvedTarget: resolvedTarget,
            anchorPoint: anchorPoint
        ) ?? false
    }

    @discardableResult
    func showInteractiveDuringDrag(
        target: WindowActionTarget,
        anchorPoint: CGPoint,
        undoSnapshot: WindowGestureUndoSnapshot
    ) -> Bool {
        controller?.showInteractiveDuringDrag(
            target: target,
            anchorPoint: anchorPoint,
            undoSnapshot: undoSnapshot
        ) ?? false
    }

    func updateInteractive(pointerLocation: CGPoint) {
        controller?.updateInteractive(pointerLocation: pointerLocation)
    }

    func finishInteractive(pointerLocation: CGPoint, target: WindowActionTarget?) {
        controller?.finishInteractive(pointerLocation: pointerLocation, target: target)
    }

    func cancelInteractive() {
        controller?.cancelInteractive()
    }
}

final class SnapHUDPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}
