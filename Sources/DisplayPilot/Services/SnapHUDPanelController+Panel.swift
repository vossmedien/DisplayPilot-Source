import AppKit

@MainActor
extension SnapHUDPanelController {
    func existingOrCreatePanel() -> SnapHUDPanel {
        if let panel {
            return panel
        }

        let panel = SnapHUDPanel(
            contentRect: NSRect(x: 0, y: 0, width: Metrics.width, height: Metrics.singleDisplayHeight),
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
        self.panel = panel
        return panel
    }

    func makeDisplayItems(targetFrame: CGRect?) -> [WindowDisplayTransferItem] {
        let targetScreen = targetFrame.flatMap {
            WindowRecoveryService.bestScreen(for: $0)
        } ?? NSScreen.displayPilotBestScreen(
            for: CGRect(origin: NSEvent.mouseLocation, size: CGSize(width: 1, height: 1))
        ) ?? NSScreen.main ?? NSScreen.screens.first

        return NSScreen.screens
            .sorted { $0.frame.minX < $1.frame.minX }
            .compactMap { screen in
                guard let key = screen.displayPersistentID ??
                        screen.displayDirectID.map({ "display-\($0)" })
                else {
                    return nil
                }

                return WindowDisplayTransferItem(
                    displayKey: key,
                    title: screen.localizedName,
                    isBuiltIn: screen.displayDirectID.map(CGDisplayIsBuiltin) == 1,
                    isSelected: screen.displayDirectID == targetScreen?.displayDirectID
                )
            }
    }

    func position(
        _ panel: NSPanel,
        targetFrame: CGRect?,
        anchorPoint: CGPoint? = nil
    ) {
        let screen = targetFrame.flatMap {
            WindowRecoveryService.bestScreen(for: $0)
        } ?? NSScreen.displayPilotBestScreen(
            for: CGRect(origin: NSEvent.mouseLocation, size: CGSize(width: 1, height: 1))
        ) ?? NSScreen.main ?? NSScreen.screens.first

        let visibleFrame = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1200, height: 800)
        let height = Metrics.singleDisplayHeight +
            (windowLayoutStore.hasAccessibilityPermission ? 0 : Metrics.permissionHeight)
        let size = CGSize(
            width: min(Metrics.width, visibleFrame.width - 24),
            height: min(height, visibleFrame.height - 24)
        )

        let origin: CGPoint
        if let anchorPoint {
            origin = Self.clampedOrigin(
                CGPoint(x: anchorPoint.x + 12, y: anchorPoint.y - size.height - 12),
                size: size,
                visibleFrame: visibleFrame
            )
        } else if let targetFrame, !targetFrame.isEmpty {
            origin = Self.contextualOrigin(
                targetFrame: targetFrame,
                size: size,
                visibleFrame: visibleFrame
            )
        } else {
            origin = CGPoint(
                x: visibleFrame.midX - size.width / 2,
                y: visibleFrame.midY - size.height / 2
            )
        }

        panel.setFrame(NSRect(origin: origin, size: size), display: true)
    }

    func positionInteractive(
        _ panel: NSPanel,
        targetFrame: CGRect?,
        anchorPoint: CGPoint,
        spaceCount: Int,
        displayCount: Int
    ) {
        let screen = targetFrame.flatMap {
            WindowRecoveryService.bestScreen(for: $0)
        } ?? NSScreen.displayPilotBestScreen(
            for: CGRect(origin: anchorPoint, size: CGSize(width: 1, height: 1))
        ) ?? NSScreen.main ?? NSScreen.screens.first
        let visibleFrame = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1200, height: 800)
        panel.setFrame(
            WindowDragSnapOverlayLayout.radialFrame(
                anchor: anchorPoint, visibleFrame: visibleFrame,
                transferCount: spaceCount + displayCount
            ),
            display: panel.isVisible
        )
    }

    nonisolated static func contextualOrigin(
        targetFrame: CGRect,
        size: CGSize,
        visibleFrame: CGRect
    ) -> CGPoint {
        let preferredOrigin = CGPoint(
            x: targetFrame.maxX - size.width - Metrics.windowInset,
            y: targetFrame.maxY - size.height - Metrics.titleBarInset
        )
        return clampedOrigin(preferredOrigin, size: size, visibleFrame: visibleFrame)
    }

    func installDismissMonitors(for panel: NSPanel) {
        outsideClickMonitor.start(
            popoverWindow: { [weak panel] in panel },
            statusItemWindow: { nil },
            onOutsideClick: { [weak self] in self?.hide() }
        )
        removeEscapeMonitor()
        escapeMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard event.keyCode == 53 else {
                return event
            }
            Task { @MainActor [weak self] in
                self?.hide()
            }
            return nil
        }
    }

    func removeEscapeMonitor() {
        if let interactiveEscapeMonitor {
            NSEvent.removeMonitor(interactiveEscapeMonitor)
            self.interactiveEscapeMonitor = nil
        }
        if let escapeMonitor {
            NSEvent.removeMonitor(escapeMonitor)
            self.escapeMonitor = nil
        }
    }

    func removeDismissMonitors() {
        outsideClickMonitor.stop()
        removeEscapeMonitor()
    }

    nonisolated static func clampedOrigin(
        _ origin: CGPoint,
        size: CGSize,
        visibleFrame: CGRect
    ) -> CGPoint {
        CGPoint(
            x: min(max(origin.x, visibleFrame.minX), visibleFrame.maxX - size.width),
            y: min(max(origin.y, visibleFrame.minY), visibleFrame.maxY - size.height)
        )
    }
}
