import AppKit
import CoreGraphics

@MainActor
final class ScreenSelectionCoordinator {
    typealias PointHoverHandler = @MainActor @Sendable (ScreenSelectionResult) -> Void
    typealias PointCommitHandler = @MainActor @Sendable () -> Void

    var panels: [ScreenSelectionPanelContext] = []
    private var continuation: CheckedContinuation<ScreenSelectionResult, Error>?
    private var hoverHandler: PointHoverHandler?
    private var pointCommitHandler: PointCommitHandler?
    private var mode: ScreenSelectionMode = .region
    private var currentPointByDisplayID: [CGDirectDisplayID: CGPoint] = [:]
    private var isFinishing = false
    private var localKeyMonitor: Any?
    private var globalKeyMonitor: Any?
    let panelCache: ScreenSelectionPanelCache

    init(panelCache: ScreenSelectionPanelCache = ScreenSelectionPanelCache()) {
        self.panelCache = panelCache
    }

    func cancel() {
        finish(.failure(ScreenSelectionError.cancelled))
    }

    func begin(
        mode: ScreenSelectionMode,
        onHover: PointHoverHandler?,
        onCommit: PointCommitHandler?,
        onPrepared: (@MainActor @Sendable () -> Void)? = nil,
        frozenImages: [CGDirectDisplayID: CGImage] = [:],
        windows: [ScreenSelectionWindowTarget] = []
    ) async throws -> ScreenSelectionResult {
        cancel()
        guard !NSScreen.screens.isEmpty else { throw ScreenSelectionError.noDisplays }
        self.mode = mode
        self.hoverHandler = onHover
        self.pointCommitHandler = onCommit
        isFinishing = false
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                self.continuation = continuation
                installKeyMonitors()
                onPrepared?()
                createPanels(mode: mode, frozenImages: frozenImages, windows: windows)
                ScreenSelectionCursorController.shared.begin()
                orderPanelsFront()
                updatePointFromSystemCursor(notifiesHover: mode == .point)
            }
        } onCancel: {
            Task { @MainActor [weak self] in self?.cancel() }
        }
    }

    private func orderPanelsFront() {
        panels.forEach { $0.panel.orderFrontRegardless() }
        let cursor = NSEvent.mouseLocation
        let target = panels.first { $0.panel.frame.contains(cursor) } ?? panels.first
        target?.panel.makeKeyAndOrderFront(nil)
        if let target {
            target.panel.makeFirstResponder(target.view)
            target.view.activateSelectionCursor()
        }
    }

    private func installKeyMonitors() {
        removeKeyMonitors()
        localKeyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self else { return event }
            return self.handleKeyEvent(event) ? nil : event
        }
        globalKeyMonitor = NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { [weak self] event in
            Task { @MainActor in
                _ = self?.handleKeyEvent(event)
            }
        }
    }

    private func removeKeyMonitors() {
        if let localKeyMonitor {
            NSEvent.removeMonitor(localKeyMonitor)
            self.localKeyMonitor = nil
        }
        if let globalKeyMonitor {
            NSEvent.removeMonitor(globalKeyMonitor)
            self.globalKeyMonitor = nil
        }
    }

    private func handleKeyEvent(_ event: NSEvent) -> Bool {
        if event.keyCode == 53 {
            cancel()
            return true
        }
        guard mode == .point else { return false }
        switch event.keyCode {
        case 36, 76:
            selectPointAtSystemCursor()
            return true
        case 123, 124, 125, 126:
            let distance: CGFloat = event.modifierFlags.contains(.shift) ? 10 : 1
            switch event.keyCode {
            case 123: moveSystemCursor(by: CGVector(dx: -distance, dy: 0))
            case 124: moveSystemCursor(by: CGVector(dx: distance, dy: 0))
            case 125: moveSystemCursor(by: CGVector(dx: 0, dy: -distance))
            default: moveSystemCursor(by: CGVector(dx: 0, dy: distance))
            }
            return true
        default:
            return false
        }
    }

    private func selectPointAtSystemCursor() {
        let cursor = NSEvent.mouseLocation
        guard let context = panels.first(where: { $0.panel.frame.contains(cursor) }) else { return }
        let local = context.panel.convertPoint(fromScreen: cursor)
        context.view.updatePoint(local)
        handlePoint(local, panel: context.panel, displayID: context.displayID, selects: true)
    }

    func handlePoint(
        _ localPoint: CGPoint,
        panel: ScreenSelectionPanel,
        displayID: CGDirectDisplayID,
        selects: Bool
    ) {
        let appKitPoint = panel.convertPoint(toScreen: localPoint)
        let globalPoint = ScreenCoordinateMapper.coreGraphicsPoint(
            fromAppKit: appKitPoint,
            mainDisplayHeight: CGDisplayBounds(CGMainDisplayID()).height
        )
        currentPointByDisplayID[displayID] = globalPoint
        let result = ScreenSelectionResult(
            displayID: displayID,
            globalPoint: globalPoint,
            globalRect: CGRect(origin: globalPoint, size: CGSize(width: 1, height: 1))
        )
        if selects {
            pointCommitHandler?()
            finish(.success(result))
        } else {
            hoverHandler?(result)
        }
    }

    func handleRegion(_ localRect: CGRect, panel: ScreenSelectionPanel, displayID: CGDirectDisplayID) {
        guard localRect.width >= 3, localRect.height >= 3 else {
            NSSound.beep()
            return
        }
        let appKitRect = panel.convertToScreen(localRect)
        let globalRect = ScreenCoordinateMapper.coreGraphicsRect(
            fromAppKit: appKitRect,
            mainDisplayHeight: CGDisplayBounds(CGMainDisplayID()).height
        )
        finish(.success(ScreenSelectionResult(
            displayID: displayID,
            globalPoint: CGPoint(x: globalRect.midX, y: globalRect.midY),
            globalRect: globalRect
        )))
    }

    func handleWindow(_ window: ScreenSelectionWindowTarget, displayID: CGDirectDisplayID) {
        finish(.success(ScreenSelectionResult(
            displayID: displayID, globalPoint: CGPoint(x: window.frame.midX, y: window.frame.midY),
            globalRect: window.frame, window: window
        )))
    }

    func moveSystemCursor(by vector: CGVector) {
        let mainHeight = CGDisplayBounds(CGMainDisplayID()).height
        let current = ScreenCoordinateMapper.coreGraphicsPoint(
            fromAppKit: NSEvent.mouseLocation,
            mainDisplayHeight: mainHeight
        )
        let next = CGPoint(x: current.x + vector.dx, y: current.y - vector.dy)
        CGWarpMouseCursorPosition(next)
        updatePointFromSystemCursor(notifiesHover: true)
    }

    private func updatePointFromSystemCursor(notifiesHover: Bool) {
        let cursor = NSEvent.mouseLocation
        guard let context = panels.first(where: { $0.panel.frame.contains(cursor) }) else { return }
        let local = context.panel.convertPoint(fromScreen: cursor)
        context.view.updatePoint(local)
        context.view.onPointMoved?(local)
        if !notifiesHover {
            currentPointByDisplayID[context.displayID] = ScreenCoordinateMapper.coreGraphicsPoint(
                fromAppKit: cursor,
                mainDisplayHeight: CGDisplayBounds(CGMainDisplayID()).height
            )
        }
    }

    private func finish(_ result: Result<ScreenSelectionResult, Error>) {
        guard !isFinishing else { return }
        isFinishing = true
        let continuation = continuation
        self.continuation = nil
        hoverHandler = nil
        pointCommitHandler = nil
        removeKeyMonitors()
        panels.forEach {
            $0.panel.orderOut(nil)
            $0.view.frozenImage = nil
            $0.view.clearWindowSelection()
        }
        panels.removeAll()
        ScreenSelectionCursorController.shared.end()
        continuation?.resume(with: result)
        isFinishing = false
    }
}
