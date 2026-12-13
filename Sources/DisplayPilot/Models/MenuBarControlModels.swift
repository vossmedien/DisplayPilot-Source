import Foundation

enum MenuBarItemPlacement: String, Codable, CaseIterable, Sendable {
    case system
    case shelf
    case group
    case hidden

    var title: String {
        switch self {
        case .system:
            L10n.string("menuBar.placement.system", "In macOS-Menüleiste")
        case .shelf:
            L10n.string("menuBar.placement.shelf", "Direkt in Display-Ablage")
        case .group:
            L10n.string("menuBar.placement.group", "In Gruppe")
        case .hidden:
            L10n.string("menuBar.placement.hidden", "Vollständig verbergen")
        }
    }

    var systemImage: String {
        switch self {
        case .system:
            "menubar.rectangle"
        case .shelf:
            "rectangle.topthird.inset.filled"
        case .group:
            "folder"
        case .hidden:
            "eye.slash"
        }
    }
}

struct MenuBarItemRule: Codable, Equatable, Identifiable, Sendable {
    var itemID: String
    var placement: MenuBarItemPlacement
    var groupID: String?
    var usesAllDisplays: Bool
    var visibleDisplayIDs: [String]
    var sortOrder: Int

    var id: String { itemID }

    init(
        itemID: String,
        placement: MenuBarItemPlacement = .system,
        groupID: String? = nil,
        usesAllDisplays: Bool? = nil,
        visibleDisplayIDs: [String] = [],
        sortOrder: Int = 0
    ) {
        self.itemID = itemID
        self.placement = placement
        self.groupID = groupID
        self.usesAllDisplays = usesAllDisplays ?? visibleDisplayIDs.isEmpty
        self.visibleDisplayIDs = visibleDisplayIDs
        self.sortOrder = sortOrder
    }

    func isVisible(on displayID: String) -> Bool {
        usesAllDisplays || visibleDisplayIDs.contains(displayID)
    }

    private enum CodingKeys: String, CodingKey {
        case itemID, placement, groupID, usesAllDisplays, visibleDisplayIDs, sortOrder
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.itemID = try container.decode(String.self, forKey: .itemID)
        self.placement = try container.decodeIfPresent(MenuBarItemPlacement.self, forKey: .placement) ?? .system
        self.groupID = try container.decodeIfPresent(String.self, forKey: .groupID)
        self.visibleDisplayIDs = try container.decodeIfPresent([String].self, forKey: .visibleDisplayIDs) ?? []
        self.usesAllDisplays = try container.decodeIfPresent(Bool.self, forKey: .usesAllDisplays)
            ?? visibleDisplayIDs.isEmpty
        self.sortOrder = try container.decodeIfPresent(Int.self, forKey: .sortOrder) ?? 0
    }
}

struct MenuBarItemGroup: Codable, Equatable, Identifiable, Sendable {
    static let maximumNameLength = 40

    var id: String
    var name: String
    var systemImage: String
    var sortOrder: Int

    init(
        id: String = UUID().uuidString,
        name: String,
        systemImage: String = "folder",
        sortOrder: Int = 0
    ) {
        self.id = id
        self.name = name
        self.systemImage = systemImage
        self.sortOrder = sortOrder
    }
}

struct MenuBarControlSettings: Codable, Equatable, Sendable {
    var isEnabled: Bool
    var usesManagedHiddenSection: Bool
    var automaticallyCollapses: Bool
    var autoCollapseDelay: Double
    var showsDisplayShelves: Bool
    var showsShelfLeftOfNotch: Bool
    var groups: [MenuBarItemGroup]
    var itemRules: [MenuBarItemRule]

    var hasManagedItems: Bool {
        itemRules.contains { $0.placement != .system }
    }

    init(
        isEnabled: Bool = false,
        usesManagedHiddenSection: Bool = true,
        automaticallyCollapses: Bool = true,
        autoCollapseDelay: Double = 4,
        showsDisplayShelves: Bool = true,
        showsShelfLeftOfNotch: Bool = true,
        groups: [MenuBarItemGroup] = [],
        itemRules: [MenuBarItemRule] = []
    ) {
        self.isEnabled = isEnabled
        self.usesManagedHiddenSection = usesManagedHiddenSection
        self.automaticallyCollapses = automaticallyCollapses
        self.autoCollapseDelay = autoCollapseDelay
        self.showsDisplayShelves = showsDisplayShelves
        self.showsShelfLeftOfNotch = showsShelfLeftOfNotch
        self.groups = groups
        self.itemRules = itemRules
    }

    private enum CodingKeys: String, CodingKey {
        case isEnabled
        case usesManagedHiddenSection
        case automaticallyCollapses
        case autoCollapseDelay
        case showsDisplayShelves
        case showsShelfLeftOfNotch
        case groups
        case itemRules
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.isEnabled = try container.decodeIfPresent(Bool.self, forKey: .isEnabled) ?? false
        self.usesManagedHiddenSection = try container.decodeIfPresent(Bool.self, forKey: .usesManagedHiddenSection) ?? true
        self.automaticallyCollapses = try container.decodeIfPresent(Bool.self, forKey: .automaticallyCollapses) ?? true
        self.autoCollapseDelay = try container.decodeIfPresent(Double.self, forKey: .autoCollapseDelay) ?? 4
        self.showsDisplayShelves = try container.decodeIfPresent(Bool.self, forKey: .showsDisplayShelves) ?? true
        self.showsShelfLeftOfNotch = try container.decodeIfPresent(Bool.self, forKey: .showsShelfLeftOfNotch) ?? true
        self.groups = try container.decodeIfPresent([MenuBarItemGroup].self, forKey: .groups) ?? []
        self.itemRules = try container.decodeIfPresent([MenuBarItemRule].self, forKey: .itemRules) ?? []
    }

    func normalized() -> MenuBarControlSettings {
        var next = self
        next.autoCollapseDelay = min(max(autoCollapseDelay, 1), 30)

        var seenGroupIDs = Set<String>()
        next.groups = groups
            .map { group in
                var normalizedGroup = group
                let trimmedName = group.name.trimmingCharacters(in: .whitespacesAndNewlines)
                normalizedGroup.name = String(
                    (trimmedName.isEmpty
                        ? L10n.string("menuBar.group.untitled", "Neue Gruppe")
                        : trimmedName).prefix(MenuBarItemGroup.maximumNameLength)
                )
                if normalizedGroup.id.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    normalizedGroup.id = UUID().uuidString
                }
                if normalizedGroup.systemImage.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    normalizedGroup.systemImage = "folder"
                }
                return normalizedGroup
            }
            .filter { seenGroupIDs.insert($0.id).inserted }
            .sorted { lhs, rhs in
                lhs.sortOrder == rhs.sortOrder ? lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending : lhs.sortOrder < rhs.sortOrder
            }

        let validGroupIDs = Set(next.groups.map(\.id))
        var seenItemIDs = Set<String>()
        next.itemRules = itemRules.compactMap { rule in
            let itemID = rule.itemID.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !itemID.isEmpty, seenItemIDs.insert(itemID).inserted else {
                return nil
            }

            var normalizedRule = rule
            normalizedRule.itemID = itemID
            normalizedRule.visibleDisplayIDs = rule.usesAllDisplays
                ? []
                : Array(Set(rule.visibleDisplayIDs.filter { !$0.isEmpty })).sorted()
            if normalizedRule.placement == .group {
                if let groupID = normalizedRule.groupID, validGroupIDs.contains(groupID) {
                    normalizedRule.groupID = groupID
                } else {
                    normalizedRule.placement = .shelf
                    normalizedRule.groupID = nil
                }
            } else {
                normalizedRule.groupID = nil
            }
            return normalizedRule
        }
        .sorted { lhs, rhs in
            lhs.sortOrder == rhs.sortOrder ? lhs.itemID < rhs.itemID : lhs.sortOrder < rhs.sortOrder
        }

        return next
    }
}
