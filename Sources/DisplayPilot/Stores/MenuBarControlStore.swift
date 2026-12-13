import AppKit
import Foundation

@MainActor
final class MenuBarControlStore: ObservableObject {
    static let shared = MenuBarControlStore()

    @Published private(set) var configuration: MenuBarControlSettings
    @Published var items: [MenuBarItemDescriptor] = []
    @Published var displays: [MenuBarDisplayDescriptor] = []
    @Published var isRefreshing = false
    @Published private(set) var isManagedSectionExpanded = true
    @Published var lastError: String?

    var onRuntimeStateChanged: (() -> Void)?
    var onMoveItemRequested: ((String, MenuBarItemPlacement) -> Void)?
    var onActivateItemRequested: ((String) -> Void)?
    var onManagedExpansionRequested: ((Bool) -> Void)?

    var hasDiscoveredManagedItems: Bool {
        let discoveredItemIDs = Set(items.map(\.id))
        return configuration.itemRules.contains {
            $0.placement != .system && discoveredItemIDs.contains($0.itemID)
        }
    }

    private let settingsStore: DisplayPilotSettingsStore
    let itemService: any MenuBarItemDiscovering & MenuBarItemActivating
    let screenService: any MenuBarScreenProviding
    let runtimeAccessProvider: @MainActor () -> Bool
    var iconCache: [String: NSImage] = [:]
    var refreshTask: Task<Void, Never>?
    var refreshGeneration: UInt64 = 0
    var isSessionSecuritySuspended = false

    init(
        settingsStore: DisplayPilotSettingsStore = .shared,
        itemService: any MenuBarItemDiscovering & MenuBarItemActivating = MenuBarAXService(),
        screenService: any MenuBarScreenProviding = MenuBarScreenService(),
        runtimeAccessProvider: @escaping @MainActor () -> Bool = { true }
    ) {
        self.settingsStore = settingsStore
        self.itemService = itemService
        self.screenService = screenService
        self.runtimeAccessProvider = runtimeAccessProvider
        self.configuration = settingsStore.settings.menuBarControl.normalized()
        self.displays = screenService.currentDisplays()
    }

    func setEnabled(_ value: Bool) {
        if value, !configuration.isEnabled {
            // A disabled interval can include revoked Accessibility access or
            // removed status items. Never recreate the separator from the
            // stale pre-disable discovery snapshot.
            items = []
        }
        mutate { $0.isEnabled = value }
        if value, hasRuntimeAccess {
            refresh()
        } else {
            refreshTask?.cancel()
            refreshTask = nil
            isRefreshing = false
        }
    }

    func setUsesManagedHiddenSection(_ value: Bool) {
        mutate { $0.usesManagedHiddenSection = value }
    }

    func setAutomaticallyCollapses(_ value: Bool) {
        mutate { $0.automaticallyCollapses = value }
    }

    func setAutoCollapseDelay(_ value: Double) {
        mutate { $0.autoCollapseDelay = value }
    }

    func setShowsDisplayShelves(_ value: Bool) {
        mutate { $0.showsDisplayShelves = value }
    }

    func setShowsShelfLeftOfNotch(_ value: Bool) {
        mutate { $0.showsShelfLeftOfNotch = value }
    }

    func setPlacement(_ placement: MenuBarItemPlacement, for itemID: String, groupID: String? = nil) {
        mutate { configuration in
            let nextOrder = (configuration.itemRules.map(\.sortOrder).max() ?? -1) + 1
            if let index = configuration.itemRules.firstIndex(where: { $0.itemID == itemID }) {
                configuration.itemRules[index].placement = placement
                configuration.itemRules[index].groupID = placement == .group ? groupID : nil
            } else {
                configuration.itemRules.append(MenuBarItemRule(
                    itemID: itemID,
                    placement: placement,
                    groupID: placement == .group ? groupID : nil,
                    sortOrder: nextOrder
                ))
            }
        }
        if hasRuntimeAccess { onMoveItemRequested?(itemID, placement) }
    }

    func setGroup(_ groupID: String, for itemID: String) {
        setPlacement(.group, for: itemID, groupID: groupID)
    }

    func setItem(_ itemID: String, visibleOn displayID: String, isVisible: Bool) {
        mutate { configuration in
            let nextOrder = (configuration.itemRules.map(\.sortOrder).max() ?? -1) + 1
            let index: Int
            if let existingIndex = configuration.itemRules.firstIndex(where: { $0.itemID == itemID }) {
                index = existingIndex
            } else {
                configuration.itemRules.append(MenuBarItemRule(itemID: itemID, sortOrder: nextOrder))
                index = configuration.itemRules.count - 1
            }

            var ids = Set(configuration.itemRules[index].visibleDisplayIDs)
            if configuration.itemRules[index].usesAllDisplays {
                ids = Set(displays.map(\.id))
                configuration.itemRules[index].usesAllDisplays = false
            }
            if isVisible {
                ids.insert(displayID)
            } else {
                ids.remove(displayID)
            }
            if ids == Set(displays.map(\.id)) {
                configuration.itemRules[index].usesAllDisplays = true
                configuration.itemRules[index].visibleDisplayIDs = []
            } else {
                configuration.itemRules[index].visibleDisplayIDs = Array(ids).sorted()
            }
        }
    }

    func requestMoveIntoManagedSection(itemID: String) {
        lastError = nil
        guard hasRuntimeAccess else { return }
        onMoveItemRequested?(itemID, rule(for: itemID).placement)
    }

    func setManagedSectionExpandedByUser(_ value: Bool) {
        guard hasRuntimeAccess else { return }
        onManagedExpansionRequested?(value)
    }

    func activate(itemID: String) {
        lastError = nil
        guard hasRuntimeAccess else { return }
        onActivateItemRequested?(itemID)
    }

    func activateDirectly(itemID: String) throws {
        guard hasRuntimeAccess else { throw MenuBarControlError.managedSectionUnavailable }
        try itemService.activateItem(id: itemID)
    }

    func setRuntimeError(_ error: Error) {
        lastError = error.localizedDescription
    }

    func setManagedSectionExpanded(_ value: Bool) {
        isManagedSectionExpanded = value
    }

    func rule(for itemID: String) -> MenuBarItemRule {
        configuration.itemRules.first(where: { $0.itemID == itemID }) ?? MenuBarItemRule(itemID: itemID)
    }

    func shelfEntries(for displayID: String) -> [MenuBarShelfEntry] {
        let itemByID = Dictionary(uniqueKeysWithValues: items.map { ($0.id, $0) })
        let directItems = configuration.itemRules
            .filter { $0.placement == .shelf && $0.isVisible(on: displayID) }
            .sorted { $0.sortOrder < $1.sortOrder }
            .compactMap { itemByID[$0.itemID] }
            .map(MenuBarShelfEntry.item)

        let groups = configuration.groups.sorted { $0.sortOrder < $1.sortOrder }.compactMap { group -> MenuBarShelfEntry? in
            let members = configuration.itemRules
                .filter { $0.placement == .group && $0.groupID == group.id && $0.isVisible(on: displayID) }
                .sorted { $0.sortOrder < $1.sortOrder }
                .compactMap { itemByID[$0.itemID] }
            return members.isEmpty ? nil : .group(group, members)
        }
        return directItems + groups
    }

    func mutate(_ update: (inout MenuBarControlSettings) -> Void) {
        var next = configuration
        update(&next)
        next = next.normalized()
        configuration = next
        settingsStore.setMenuBarControlSettings(next)
        onRuntimeStateChanged?()
    }

    func applyConfiguration(_ configuration: MenuBarControlSettings) {
        self.configuration = configuration.normalized()
        settingsStore.setMenuBarControlSettings(self.configuration)
        if self.configuration.isEnabled, hasRuntimeAccess { refresh() }
        onRuntimeStateChanged?()
    }

}
