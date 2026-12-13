import Foundation

enum WindowSpaceKind: String, Codable, Equatable, Sendable {
    case user
    case fullScreen
    case unknown

    init(rawType: Int) {
        switch rawType {
        case 0:
            self = .user
        case 4:
            self = .fullScreen
        default:
            self = .unknown
        }
    }
}

struct WindowSpaceReference: Codable, Equatable, Hashable, Sendable {
    var managedSpaceID: UInt64?
    var spaceUUID: String?
    var displayIdentifier: String?
    var displayIndex: Int?
    var spaceIndex: Int?
    var globalIndex: Int?
    var kind: WindowSpaceKind
    var isOnAllSpaces: Bool

    init(
        managedSpaceID: UInt64? = nil,
        spaceUUID: String? = nil,
        displayIdentifier: String? = nil,
        displayIndex: Int? = nil,
        spaceIndex: Int? = nil,
        globalIndex: Int? = nil,
        kind: WindowSpaceKind = .unknown,
        isOnAllSpaces: Bool = false
    ) {
        self.managedSpaceID = managedSpaceID
        self.spaceUUID = Self.normalizedUUID(spaceUUID)
        self.displayIdentifier = displayIdentifier?.nilIfBlank
        self.displayIndex = displayIndex
        self.spaceIndex = spaceIndex
        self.globalIndex = globalIndex
        self.kind = kind
        self.isOnAllSpaces = isOnAllSpaces
    }

    static let allSpaces = WindowSpaceReference(isOnAllSpaces: true)

    var stableIdentifier: String {
        if isOnAllSpaces {
            return "all-spaces"
        }
        if let spaceUUID {
            return "uuid:\(spaceUUID)"
        }
        if let displayIdentifier, let spaceIndex {
            return "display:\(displayIdentifier):\(spaceIndex)"
        }
        if let displayIndex, let spaceIndex {
            return "display-index:\(displayIndex):\(spaceIndex)"
        }
        if let globalIndex {
            return "global:\(globalIndex)"
        }
        return "managed:\(managedSpaceID ?? 0)"
    }

    var displayName: String {
        if isOnAllSpaces {
            return L10n.string("windows.layout.space.all", "Alle Spaces")
        }
        if let globalIndex {
            return L10n.format("windows.layout.space.number", "Space %d", globalIndex + 1)
        }
        if let spaceIndex {
            return L10n.format("windows.layout.space.number", "Space %d", spaceIndex + 1)
        }
        return L10n.string("windows.layout.space.unknown", "Space")
    }

    private static func normalizedUUID(_ value: String?) -> String? {
        value?.nilIfBlank
    }
}

struct ManagedWindowSpace: Equatable, Sendable {
    let managedSpaceID: UInt64
    let spaceUUID: String?
    let displayIdentifier: String?
    let displayIndex: Int
    let spaceIndex: Int
    let globalIndex: Int
    let kind: WindowSpaceKind

    var reference: WindowSpaceReference {
        WindowSpaceReference(
            managedSpaceID: managedSpaceID,
            spaceUUID: spaceUUID,
            displayIdentifier: displayIdentifier,
            displayIndex: displayIndex,
            spaceIndex: spaceIndex,
            globalIndex: globalIndex,
            kind: kind
        )
    }
}

struct WindowSpaceTransferItem: Identifiable, Equatable, Sendable {
    let reference: WindowSpaceReference
    let title: String
    let isSelected: Bool

    var id: String {
        reference.stableIdentifier
    }
}

struct WindowSpaceTopology: Equatable, Sendable {
    let spaces: [ManagedWindowSpace]

    func reference(forManagedSpaceIDs managedSpaceIDs: [UInt64]) -> WindowSpaceReference? {
        let uniqueIDs = Array(Set(managedSpaceIDs))
        guard !uniqueIDs.isEmpty else {
            return nil
        }
        guard uniqueIDs.count == 1, let managedSpaceID = uniqueIDs.first else {
            return .allSpaces
        }

        return spaces.first(where: { $0.managedSpaceID == managedSpaceID })?.reference
            ?? WindowSpaceReference(managedSpaceID: managedSpaceID)
    }

    func resolve(_ reference: WindowSpaceReference) -> ManagedWindowSpace? {
        guard !reference.isOnAllSpaces else {
            return nil
        }

        if let spaceUUID = reference.spaceUUID,
           let match = spaces.first(where: { $0.spaceUUID == spaceUUID }) {
            return match
        }

        if let managedSpaceID = reference.managedSpaceID,
           let match = spaces.first(where: { $0.managedSpaceID == managedSpaceID }) {
            return match
        }

        if let displayIdentifier = reference.displayIdentifier,
           let spaceIndex = reference.spaceIndex,
           let match = spaces.first(where: {
               $0.displayIdentifier == displayIdentifier &&
                   $0.spaceIndex == spaceIndex &&
                   $0.kind == reference.kind
           }) {
            return match
        }

        if let displayIndex = reference.displayIndex,
           let spaceIndex = reference.spaceIndex,
           let match = spaces.first(where: {
               $0.displayIndex == displayIndex &&
                   $0.spaceIndex == spaceIndex &&
                   $0.kind == reference.kind
           }) {
            return match
        }

        if let globalIndex = reference.globalIndex {
            return spaces.first(where: {
                $0.globalIndex == globalIndex && $0.kind == reference.kind
            })
        }

        return nil
    }

    var userSpaceReferences: [WindowSpaceReference] {
        spaces
            .filter { $0.kind == .user }
            .sorted { $0.globalIndex < $1.globalIndex }
            .map(\.reference)
    }
}

enum WindowSpaceRestoreOutcome: Equatable, Sendable {
    case unchanged
    case moved
    case targetUnavailable
    case unsupported
    case failed

    var movedWindow: Bool {
        self == .moved
    }

    var unresolved: Bool {
        switch self {
        case .targetUnavailable, .unsupported, .failed:
            true
        case .unchanged, .moved:
            false
        }
    }
}

private extension String {
    var nilIfBlank: String? {
        let trimmed = trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}
