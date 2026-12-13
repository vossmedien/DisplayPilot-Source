import AppKit
import SwiftUI

@MainActor
final class MenuBarShelfController {
    let store: MenuBarControlStore
    private let screenService: any MenuBarScreenProviding
    private var panelsByDisplayID: [String: NSPanel] = [:]
    var groupPanel: NSPanel?
    private var observers: [NSObjectProtocol] = []
    var outsideClickMonitor: Any?

    init(
        store: MenuBarControlStore,
        screenService: any MenuBarScreenProviding = MenuBarScreenService()
    ) {
        self.store = store
        self.screenService = screenService
    }

    func start() {
        let screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.refresh()
            }
        }
        let activationObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.refresh()
            }
        }
        observers = [screenObserver, activationObserver]
        refresh()
    }

    func stop() {
        observers.forEach {
            NotificationCenter.default.removeObserver($0)
            NSWorkspace.shared.notificationCenter.removeObserver($0)
        }
        observers = []
        closeGroupPanel()
        panelsByDisplayID.values.forEach { $0.close() }
        panelsByDisplayID = [:]
    }

    func refresh() {
        let configuration = store.configuration
        guard configuration.isEnabled, configuration.showsDisplayShelves else {
            panelsByDisplayID.values.forEach { $0.orderOut(nil) }
            closeGroupPanel()
            return
        }

        let activeDisplayIDs = Set(store.displays.map(\.id))
        for (displayID, panel) in panelsByDisplayID where !activeDisplayIDs.contains(displayID) {
            panel.close()
            panelsByDisplayID.removeValue(forKey: displayID)
        }

        let frontmostMenuMaxX = screenService.frontmostApplicationMenuMaxX()
        for display in store.displays {
            guard !display.hasNotch || configuration.showsShelfLeftOfNotch else {
                panelsByDisplayID[display.id]?.orderOut(nil)
                continue
            }
            let entries = store.shelfEntries(for: display.id)
            let leftmostNativeItemX = nativeItemBoundary(for: display.id)
            let displayFrame = display.frame.cgRect
            let menuMaxX = displayFrame.contains(CGPoint(x: frontmostMenuMaxX, y: displayFrame.midY))
                ? frontmostMenuMaxX
                : displayFrame.minX + 80
            guard let frame = MenuBarShelfLayoutResolver.frame(
                display: display,
                entryCount: entries.count,
                frontmostMenuMaxX: menuMaxX,
                leftmostNativeItemX: leftmostNativeItemX
            ) else {
                panelsByDisplayID[display.id]?.orderOut(nil)
                continue
            }

            let visibleEntries = condensedEntries(entries, fitting: frame.width)
            let panel = panelsByDisplayID[display.id] ?? makePanel(displayID: display.id)
            panelsByDisplayID[display.id] = panel
            panel.setFrame(frame, display: false)
            panel.contentViewController = NSHostingController(
                rootView: MenuBarShelfView(
                    entries: visibleEntries,
                    icon: { [weak store] item in store?.icon(for: item) ?? NSImage() },
                    onSelect: { [weak self] entry in
                        self?.handleSelection(entry, display: display)
                    }
                )
            )
            panel.orderFrontRegardless()
        }
    }

    private func makePanel(displayID: String) -> NSPanel {
        let panel = NSPanel(
            contentRect: .zero,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.identifier = NSUserInterfaceItemIdentifier("displayPilot.menuBarShelf.\(displayID)")
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        panel.hidesOnDeactivate = false
        panel.isFloatingPanel = true
        panel.becomesKeyOnlyIfNeeded = true
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.isMovable = false
        panel.ignoresMouseEvents = false
        return panel
    }

    private func nativeItemBoundary(for displayID: String) -> CGFloat? {
        let geometries = WindowDragSnapScreenGeometry.current()
        return store.items
            .flatMap(\.frames)
            .filter { $0.displayID == displayID }
            .map { frame in
                WindowDragSnapCoordinateMapper.appKitPoint(
                    fromQuartz: CGPoint(x: frame.quartzFrame.cgRect.minX, y: frame.quartzFrame.cgRect.midY),
                    geometries: geometries
                ).x
            }
            .filter { $0 > 0 }
            .min()
    }

    private func condensedEntries(_ entries: [MenuBarShelfEntry], fitting width: CGFloat) -> [MenuBarShelfEntry] {
        let maximumCount = max(1, Int((width - MenuBarShelfLayoutResolver.horizontalPadding * 2) / MenuBarShelfLayoutResolver.itemWidth))
        guard entries.count > maximumCount, maximumCount > 1 else {
            return Array(entries.prefix(maximumCount))
        }
        let visible = Array(entries.prefix(maximumCount - 1))
        let overflowItems = entries.dropFirst(maximumCount - 1).flatMap { entry -> [MenuBarItemDescriptor] in
            switch entry {
            case .item(let item):
                [item]
            case .group(_, let items):
                items
            }
        }
        let overflowGroup = MenuBarItemGroup(
            id: "displayPilot-overflow",
            name: L10n.string("menuBar.group.more", "Weitere"),
            systemImage: "ellipsis",
            sortOrder: Int.max
        )
        return visible + [.group(overflowGroup, overflowItems)]
    }

    private func handleSelection(_ entry: MenuBarShelfEntry, display: MenuBarDisplayDescriptor) {
        switch entry {
        case .item(let item):
            closeGroupPanel()
            store.activate(itemID: item.id)
        case .group(let group, let items):
            showGroupPanel(group: group, items: items, display: display)
        }
    }

}
