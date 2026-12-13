import Foundation

enum ClipboardCollectionIconKind: String, Codable, CaseIterable, Sendable {
    case sfSymbol
    case emoji
}

struct ClipboardCollection: Codable, Equatable, Identifiable, Sendable {
    var id: String
    var name: String
    var colorHex: String
    var createdAt: Date
    var updatedAt: Date
    var isSharedWithMCP: Bool
    var iconKind: ClipboardCollectionIconKind
    var iconValue: String
    var sortRank: Double
    var orderUpdatedAt: Date?

    init(
        id: String = UUID().uuidString,
        name: String,
        colorHex: String = "#5E5CE6",
        createdAt: Date = Date(),
        updatedAt: Date = Date(),
        isSharedWithMCP: Bool = false,
        iconKind: ClipboardCollectionIconKind = .sfSymbol,
        iconValue: String = "folder.fill",
        sortRank: Double = 0,
        orderUpdatedAt: Date? = nil
    ) {
        self.id = id
        self.name = name
        self.colorHex = colorHex
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.isSharedWithMCP = isSharedWithMCP
        self.iconKind = iconKind
        self.iconValue = iconValue
        self.sortRank = sortRank
        self.orderUpdatedAt = orderUpdatedAt
    }

    private enum CodingKeys: String, CodingKey {
        case id, name, colorHex, createdAt, updatedAt, isSharedWithMCP
        case iconKind, iconValue, sortRank, orderUpdatedAt
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        name = try container.decode(String.self, forKey: .name)
        colorHex = try container.decodeIfPresent(String.self, forKey: .colorHex) ?? "#5E5CE6"
        createdAt = try container.decodeIfPresent(Date.self, forKey: .createdAt) ?? Date.distantPast
        updatedAt = try container.decodeIfPresent(Date.self, forKey: .updatedAt) ?? createdAt
        isSharedWithMCP = try container.decodeIfPresent(Bool.self, forKey: .isSharedWithMCP) ?? false
        iconKind = try container.decodeIfPresent(ClipboardCollectionIconKind.self, forKey: .iconKind) ?? .sfSymbol
        iconValue = try container.decodeIfPresent(String.self, forKey: .iconValue) ?? "folder.fill"
        sortRank = try container.decodeIfPresent(Double.self, forKey: .sortRank) ?? 0
        orderUpdatedAt = try container.decodeIfPresent(Date.self, forKey: .orderUpdatedAt)
    }
}

struct SmartCollectionRule: Codable, Equatable, Identifiable, Sendable {
    var id: String
    var name: String
    var kinds: Set<ClipboardItemKind>
    var classifications: Set<ClipboardClassification>
    var sourceBundleIdentifiers: Set<String>
    var deviceIdentifiers: Set<String>
    var displayIdentifiers: Set<String>
    var workspaceIdentifiers: Set<String>
    var projectIdentifiers: Set<String>
    var requiresPinned: Bool?
    var dateScope: ClipboardSmartDateScope

    init(
        id: String = UUID().uuidString,
        name: String,
        kinds: Set<ClipboardItemKind> = [],
        classifications: Set<ClipboardClassification> = [],
        sourceBundleIdentifiers: Set<String> = [],
        deviceIdentifiers: Set<String> = [],
        displayIdentifiers: Set<String> = [],
        workspaceIdentifiers: Set<String> = [],
        projectIdentifiers: Set<String> = [],
        requiresPinned: Bool? = nil,
        dateScope: ClipboardSmartDateScope = .anyTime
    ) {
        self.id = id
        self.name = name
        self.kinds = kinds
        self.classifications = classifications
        self.sourceBundleIdentifiers = sourceBundleIdentifiers
        self.deviceIdentifiers = deviceIdentifiers
        self.displayIdentifiers = displayIdentifiers
        self.workspaceIdentifiers = workspaceIdentifiers
        self.projectIdentifiers = projectIdentifiers
        self.requiresPinned = requiresPinned
        self.dateScope = dateScope
    }

    private enum CodingKeys: String, CodingKey {
        case id, name, kinds, classifications, sourceBundleIdentifiers
        case deviceIdentifiers, displayIdentifiers, workspaceIdentifiers, projectIdentifiers
        case requiresPinned, dateScope
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        name = try container.decode(String.self, forKey: .name)
        kinds = try container.decodeIfPresent(Set<ClipboardItemKind>.self, forKey: .kinds) ?? []
        classifications = try container.decodeIfPresent(Set<ClipboardClassification>.self, forKey: .classifications) ?? []
        sourceBundleIdentifiers = try container.decodeIfPresent(Set<String>.self, forKey: .sourceBundleIdentifiers) ?? []
        deviceIdentifiers = try container.decodeIfPresent(Set<String>.self, forKey: .deviceIdentifiers) ?? []
        displayIdentifiers = try container.decodeIfPresent(Set<String>.self, forKey: .displayIdentifiers) ?? []
        workspaceIdentifiers = try container.decodeIfPresent(Set<String>.self, forKey: .workspaceIdentifiers) ?? []
        projectIdentifiers = try container.decodeIfPresent(Set<String>.self, forKey: .projectIdentifiers) ?? []
        requiresPinned = try container.decodeIfPresent(Bool.self, forKey: .requiresPinned)
        dateScope = try container.decodeIfPresent(ClipboardSmartDateScope.self, forKey: .dateScope) ?? .anyTime
    }

    mutating func replaceAdditionalSourceBundleIdentifiers(
        known: Set<String>,
        additional: Set<String>
    ) {
        sourceBundleIdentifiers.formIntersection(known)
        sourceBundleIdentifiers.formUnion(additional)
    }
}

enum ClipboardSmartDateScope: String, CaseIterable, Codable, Identifiable, Sendable {
    case anyTime
    case today
    case lastSevenDays
    case lastThirtyDays

    var id: String { rawValue }

    func dateRange(now: Date = Date(), calendar: Calendar = .current) -> ClosedRange<Date>? {
        let upperBound = now
        switch self {
        case .anyTime:
            return nil
        case .today:
            return calendar.startOfDay(for: now)...upperBound
        case .lastSevenDays:
            return (calendar.date(byAdding: .day, value: -7, to: now) ?? now)...upperBound
        case .lastThirtyDays:
            return (calendar.date(byAdding: .day, value: -30, to: now) ?? now)...upperBound
        }
    }
}
