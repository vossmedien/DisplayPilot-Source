import CoreGraphics
import Foundation

struct WindowTabGroupMember: Identifiable, Codable, Equatable, Hashable, Sendable {
    static let currentSchemaVersion = 2

    var schemaVersion: Int
    var id: String
    var bundleIdentifier: String
    var applicationName: String
    var titleHash: String?
    var appWindowSlotIndex: Int?
    var detachedPlacement: WindowTabGroupPlacement?

    init(
        schemaVersion: Int = currentSchemaVersion,
        id: String = UUID().uuidString,
        bundleIdentifier: String,
        applicationName: String,
        titleHash: String?,
        appWindowSlotIndex: Int?,
        detachedPlacement: WindowTabGroupPlacement? = nil
    ) {
        self.schemaVersion = schemaVersion
        self.id = id
        self.bundleIdentifier = bundleIdentifier
        self.applicationName = applicationName
        self.titleHash = titleHash
        self.appWindowSlotIndex = appWindowSlotIndex
        self.detachedPlacement = detachedPlacement
    }

    var displayName: String {
        let value = applicationName.trimmingCharacters(in: .whitespacesAndNewlines)
        return value.isEmpty ? bundleIdentifier : value
    }

    func matches(_ candidate: WindowTabGroupMember) -> Bool {
        guard bundleIdentifier == candidate.bundleIdentifier else { return false }
        if id == candidate.id { return true }
        if let appWindowSlotIndex, let candidateSlot = candidate.appWindowSlotIndex {
            return appWindowSlotIndex == candidateSlot
        }
        if let titleHash, let candidateHash = candidate.titleHash {
            return titleHash == candidateHash
        }
        return titleHash == nil && candidate.titleHash == nil
    }

    func normalized() -> WindowTabGroupMember? {
        let bundleID = bundleIdentifier.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard schemaVersion <= Self.currentSchemaVersion, !bundleID.isEmpty else { return nil }
        let normalizedID = id.trimmingCharacters(in: .whitespacesAndNewlines)
        let normalizedName = applicationName.trimmingCharacters(in: .whitespacesAndNewlines)
        let normalizedHash = titleHash?.trimmingCharacters(in: .whitespacesAndNewlines)
        return WindowTabGroupMember(
            id: normalizedID.isEmpty ? UUID().uuidString : normalizedID,
            bundleIdentifier: bundleID,
            applicationName: String((normalizedName.isEmpty ? bundleID : normalizedName).prefix(80)),
            titleHash: normalizedHash?.isEmpty == false ? normalizedHash : nil,
            appWindowSlotIndex: appWindowSlotIndex.map { min(max($0, 0), 127) },
            detachedPlacement: detachedPlacement?.normalized()
        )
    }
}

struct WindowTabGroupPlacement: Codable, Equatable, Hashable, Sendable {
    var normalizedFrame: CodableRect
    var displayID: String?
    var spaceReference: WindowSpaceReference?

    init(
        normalizedFrame: CodableRect,
        displayID: String? = nil,
        spaceReference: WindowSpaceReference? = nil
    ) {
        self.normalizedFrame = normalizedFrame
        self.displayID = displayID
        self.spaceReference = spaceReference
    }

    func normalized() -> WindowTabGroupPlacement {
        let preset = WindowSnapPreset(name: "group", normalizedFrame: normalizedFrame).normalized()
        let displayID = displayID?.trimmingCharacters(in: .whitespacesAndNewlines)
        return WindowTabGroupPlacement(
            normalizedFrame: preset.normalizedFrame,
            displayID: displayID?.isEmpty == false ? displayID : nil,
            spaceReference: spaceReference
        )
    }
}

struct WindowTabGroup: Identifiable, Codable, Equatable, Sendable {
    static let currentSchemaVersion = 1
    static let maximumNameLength = 40

    var schemaVersion: Int
    var id: String
    var name: String
    var members: [WindowTabGroupMember]
    var selectedMemberID: String?
    var placement: WindowTabGroupPlacement?

    init(
        schemaVersion: Int = currentSchemaVersion,
        id: String = UUID().uuidString,
        name: String,
        members: [WindowTabGroupMember],
        selectedMemberID: String? = nil,
        placement: WindowTabGroupPlacement? = nil
    ) {
        self.schemaVersion = schemaVersion
        self.id = id
        self.name = name
        self.members = members
        self.selectedMemberID = selectedMemberID
        self.placement = placement
    }

    var displayName: String {
        let value = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return value.isEmpty ? L10n.string("windows.tabGroups.untitled", "Fenstergruppe") : value
    }

    func normalized(maximumMembers: Int) -> WindowTabGroup? {
        guard schemaVersion <= Self.currentSchemaVersion else { return nil }
        var memberArray: [WindowTabGroupMember] = []
        for member in members.compactMap({ $0.normalized() }) {
            // Member ids identify one window each. Slot/title matching would
            // collapse distinct windows of the same application into one.
            guard !memberArray.contains(where: { $0.id == member.id }) else { continue }
            memberArray.append(member)
            if memberArray.count == maximumMembers { break }
        }
        guard memberArray.count >= 2 else { return nil }
        let selected = memberArray.contains(where: { $0.id == selectedMemberID })
            ? selectedMemberID
            : memberArray.first?.id
        let normalizedID = id.trimmingCharacters(in: .whitespacesAndNewlines)
        return WindowTabGroup(
            id: normalizedID.isEmpty ? UUID().uuidString : normalizedID,
            name: String(displayName.prefix(Self.maximumNameLength)),
            members: memberArray,
            selectedMemberID: selected,
            placement: placement?.normalized()
        )
    }
}

struct WindowTabGroupPresentation: Equatable, Sendable {
    struct Member: Identifiable, Equatable, Sendable {
        var id: String
        var title: String
        var bundleIdentifier: String
        var isSelected: Bool
        var isAvailable: Bool
    }

    var groupID: String
    var title: String
    var frame: CGRect
    var selectedWindowID: CGWindowID? = nil
    var selectedProcessIdentifier: pid_t? = nil
    var selectedTarget: WindowActionTarget? = nil
    var members: [Member]
    /// False while another window has focus; the strip then stays attached
    /// to the stack without claiming elevated chrome.
    var isFocused = true
}

enum WindowTabGroupHUDAction: Equatable, Sendable {
    case begin
    case completePending
    case cancelPending
    case addToGroup(String)
    case selectMember(groupID: String, memberID: String)
    case previous
    case next
    case detach
}

struct WindowTabGroupHUDState: Equatable, Sendable {
    var isEnabled: Bool
    var hasPendingMember: Bool
    var isPendingTarget: Bool
    var pendingApplicationName: String?
    var containingGroup: WindowTabGroup?
    var availableGroups: [WindowTabGroup]
}
