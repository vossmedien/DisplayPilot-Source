import AppKit
import Foundation

@MainActor
final class MenuBarHiddenSectionController {
    var onExpansionChanged: ((Bool) -> Void)?

    private weak var statusBarController: StatusBarController?
    private var separatorItem: NSStatusItem?
    private var separatorCreationTask: Task<Void, Never>?
    private var autoCollapseTimer: Timer?
    private var configuration = MenuBarControlSettings()
    private var hasDiscoveredManagedItems = false
    private(set) var isExpanded = true

    init(statusBarController: StatusBarController) {
        self.statusBarController = statusBarController
    }

    func apply(_ configuration: MenuBarControlSettings, hasDiscoveredManagedItems: Bool) {
        let hadPendingAutoCollapse = autoCollapseTimer?.isValid == true
        autoCollapseTimer?.invalidate()
        autoCollapseTimer = nil
        self.configuration = configuration
        self.hasDiscoveredManagedItems = hasDiscoveredManagedItems
        guard Self.shouldManageSection(configuration, hasDiscoveredManagedItems: hasDiscoveredManagedItems) else {
            removeItems()
            return
        }

        if hadPendingAutoCollapse, separatorItem != nil, isExpanded {
            scheduleAutoCollapse()
        }
        scheduleSeparatorCreation()
    }

    func stop() {
        removeItems()
    }

    func toggle() {
        guard prepareForUserAction() else { return }
        isExpanded ? collapse() : expand()
    }

    func expand() {
        guard prepareForUserAction() else { return }
        guard let separatorItem else {
            return
        }
        autoCollapseTimer?.invalidate()
        separatorItem.length = NSStatusItem.variableLength
        isExpanded = true
        onExpansionChanged?(true)
        scheduleAutoCollapse()
    }

    func collapse() {
        guard prepareForUserAction() else { return }
        guard let separatorItem else {
            return
        }
        autoCollapseTimer?.invalidate()
        separatorItem.length = collapseLength
        isExpanded = false
        onExpansionChanged?(false)
    }

    func expandTemporarily(minimumDelay: TimeInterval = 2.5) {
        expand()
        scheduleAutoCollapse(after: max(minimumDelay, configuration.autoCollapseDelay))
    }

    func targetPointLeftOfSeparator() -> CGPoint? {
        guard let button = separatorItem?.button,
              let window = button.window
        else {
            return nil
        }

        let appKitPoint = CGPoint(x: window.frame.minX - 14, y: window.frame.midY)
        return WindowDragSnapCoordinateMapper.quartzPoint(
            fromAppKit: appKitPoint,
            geometries: WindowDragSnapScreenGeometry.current()
        )
    }

    func targetPointRightOfControl() -> CGPoint? {
        statusBarController?.targetPointRightOfStatusItem()
    }

    private func ensureItems() {
        guard separatorItem == nil else {
            return
        }

        let separator = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        separator.autosaveName = "displayPilot.menuBarControl.separator"
        separator.isVisible = true
        if let button = separator.button {
            button.image = NSImage(systemSymbolName: "line.vertical", accessibilityDescription: nil)
            button.image?.isTemplate = true
        }

        separatorItem = separator
        isExpanded = true
    }

    private func scheduleSeparatorCreation() {
        guard separatorItem == nil, separatorCreationTask == nil else {
            return
        }
        separatorCreationTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(2))
            guard let self, !Task.isCancelled,
                  Self.shouldManageSection(
                      self.configuration,
                      hasDiscoveredManagedItems: self.hasDiscoveredManagedItems
                  )
            else {
                return
            }
            self.separatorCreationTask = nil
            self.ensureItems()
            self.statusBarController?.configureManagedSection(isAvailable: true)
        }
    }

    @discardableResult
    private func prepareForUserAction() -> Bool {
        guard Self.shouldManageSection(
            configuration,
            hasDiscoveredManagedItems: hasDiscoveredManagedItems
        ) else {
            removeItems()
            return false
        }
        separatorCreationTask?.cancel()
        separatorCreationTask = nil
        ensureItems()
        statusBarController?.configureManagedSection(isAvailable: true)
        return true
    }

    private func removeItems() {
        separatorCreationTask?.cancel()
        separatorCreationTask = nil
        autoCollapseTimer?.invalidate()
        autoCollapseTimer = nil
        if let separatorItem {
            NSStatusBar.system.removeStatusItem(separatorItem)
        }
        separatorItem = nil
        isExpanded = true
        statusBarController?.configureManagedSection(isAvailable: false)
        onExpansionChanged?(true)
    }

    private func scheduleAutoCollapse(after delay: TimeInterval? = nil) {
        guard configuration.automaticallyCollapses, isExpanded else {
            return
        }
        autoCollapseTimer?.invalidate()
        autoCollapseTimer = Timer.scheduledTimer(
            withTimeInterval: delay ?? configuration.autoCollapseDelay,
            repeats: false
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self,
                      Self.shouldManageSection(
                          self.configuration,
                          hasDiscoveredManagedItems: self.hasDiscoveredManagedItems
                      ),
                      self.configuration.automaticallyCollapses,
                      self.isExpanded
                else { return }
                if self.isMouseInsideAnyMenuBar {
                    self.scheduleAutoCollapse(after: 1)
                } else {
                    self.collapse()
                }
            }
        }
    }

    private var isMouseInsideAnyMenuBar: Bool {
        let mouse = NSEvent.mouseLocation
        return NSScreen.screens.contains { screen in
            let menuBarFrame = CGRect(
                x: screen.frame.minX,
                y: screen.visibleFrame.maxY,
                width: screen.frame.width,
                height: max(0, screen.frame.maxY - screen.visibleFrame.maxY)
            )
            return menuBarFrame.insetBy(dx: 0, dy: -3).contains(mouse)
        }
    }

    private var collapseLength: CGFloat {
        let widestDisplay = NSScreen.screens.map { $0.frame.width }.max() ?? 1728
        return min(max(widestDisplay * 2, 600), 10_000)
    }

    static func shouldManageSection(
        _ configuration: MenuBarControlSettings,
        hasDiscoveredManagedItems: Bool
    ) -> Bool {
        configuration.isEnabled
            && configuration.usesManagedHiddenSection
            && configuration.hasManagedItems
            && hasDiscoveredManagedItems
    }
}
