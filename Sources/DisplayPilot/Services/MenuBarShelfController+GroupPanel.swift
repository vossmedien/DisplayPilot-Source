import AppKit
import SwiftUI

extension MenuBarShelfController {
    func showGroupPanel(
        group: MenuBarItemGroup,
        items: [MenuBarItemDescriptor],
        display: MenuBarDisplayDescriptor
    ) {
        closeGroupPanel()
        guard !items.isEmpty else { return }

        let columns = min(items.count, 5)
        let rows = Int(ceil(Double(items.count) / Double(columns)))
        let width = CGFloat(columns) * 92 + 24
        let height = CGFloat(rows) * 72 + 46
        let screenFrame = display.frame.cgRect
        let menuBarFrame = display.menuBarFrame.cgRect
        let requestedX = NSEvent.mouseLocation.x - width / 2
        let x = min(max(requestedX, screenFrame.minX + 8), screenFrame.maxX - width - 8)
        let y = menuBarFrame.minY - height - 6

        let panel = NSPanel(
            contentRect: CGRect(x: x, y: y, width: width, height: height),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.level = .popUpMenu
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        panel.hidesOnDeactivate = false
        panel.isFloatingPanel = true
        panel.becomesKeyOnlyIfNeeded = true
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.contentViewController = NSHostingController(
            rootView: MenuBarGroupPanelView(
                group: group,
                items: items,
                icon: { [weak self] item in self?.store.icon(for: item) ?? NSImage() },
                onSelect: { [weak self] item in
                    self?.closeGroupPanel()
                    self?.store.activate(itemID: item.id)
                }
            )
        )
        groupPanel = panel
        panel.orderFrontRegardless()
        installOutsideClickMonitor()
    }

    func installOutsideClickMonitor() {
        if let outsideClickMonitor { NSEvent.removeMonitor(outsideClickMonitor) }
        outsideClickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            Task { @MainActor in self?.closeGroupPanel() }
        }
    }

    func closeGroupPanel() {
        if let outsideClickMonitor {
            NSEvent.removeMonitor(outsideClickMonitor)
            self.outsideClickMonitor = nil
        }
        groupPanel?.orderOut(nil)
        groupPanel?.close()
        groupPanel = nil
    }
}
