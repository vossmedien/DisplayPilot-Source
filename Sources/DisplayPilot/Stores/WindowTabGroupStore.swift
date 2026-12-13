import Combine
import CoreGraphics
import Foundation

struct WindowTabGroupSelectionIntent {
    let groupID: String
    let memberID: String
    let identity: WindowTabGroupRuntimeIdentity
    let expiresAt: TimeInterval
}
struct WindowTabGroupCloseIntent {
    let groupID: String
    let memberID: String
    let expiresAt: TimeInterval
}

@MainActor
final class WindowTabGroupStore: ObservableObject {
    static let selectionFocusLeaseDuration: TimeInterval = 0.75

    @Published var groups: [WindowTabGroup]
    var observedBundleIdentifiers: Set<String>
    @Published var pendingMember: WindowTabGroupMember?
    @Published var activeGroupID: String?
    @Published var presentation: WindowTabGroupPresentation?
    @Published var passivePresentations: [WindowTabGroupPresentation] = []
    @Published var isRuntimeActive = false
    @Published var isSwitching = false
    @Published var lastMessage: String?
    @Published var lastError: String?
    @Published var availableMemberIDs: Set<String> = []
    var lastActivationResult: WindowTabGroupActivationResult?
    var selectionIntent: WindowTabGroupSelectionIntent?
    // The visible slot belongs to the group, not to whichever foreign window
    // currently happens to be selected. Keeping this runtime frame separate
    // prevents late AX/focus readbacks from moving the strip (or the next tab)
    // after an otherwise completed selection hand-off.
    var containerFrameByGroupID: [String: CGRect] = [:]
    var selectionTask: Task<Bool, Never>?
    var synchronizationTask: Task<Void, Never>?
    var closeReconciliationTask: Task<Void, Never>?
    var revealTask: Task<Void, Never>?
    var revealGeneration: UInt64 = 0
    var runtimeGeneration: UInt64 = 0
    var activeShutdownGeneration: UInt64?
    var pendingRevealGeneration: UInt64?
    var closeIntentsByMemberID: [String: WindowTabGroupCloseIntent] = [:]
    var isSynchronizingGeometry = false
    var isSessionSecuritySuspended = false

    let settingsStore: DisplayPilotSettingsStore
    let windowService: any WindowTabGroupWindowManaging
    let featureAccessProvider: DisplayPilotFeatureRuntimeAccessProvider
    let recoveryAccessProvider: DisplayPilotFeatureRuntimeAccessProvider
    var onObservedApplicationsChanged: (@MainActor () -> Void)?

    init(
        settingsStore: DisplayPilotSettingsStore,
        windowService: any WindowTabGroupWindowManaging,
        featureAccessProvider: @escaping DisplayPilotFeatureRuntimeAccessProvider = { _ in true },
        recoveryAccessProvider: @escaping DisplayPilotFeatureRuntimeAccessProvider = { _ in true }
    ) {
        self.settingsStore = settingsStore
        self.windowService = windowService
        self.featureAccessProvider = featureAccessProvider
        self.recoveryAccessProvider = recoveryAccessProvider
        let groups = settingsStore.settings.windowManagement.windowTabGroups
        self.groups = groups
        self.observedBundleIdentifiers = Self.bundleIdentifiers(in: groups)
        self.windowService.onFocusOutcome = { [weak self] outcome in
            self?.handleFocusOutcome(outcome)
        }
    }

    var isEnabled: Bool {
        settingsStore.settings.windowManagement.isWindowTabGroupsEnabled
    }

    var allowsRuntimeMutation: Bool {
        isRuntimeActive
            && isEnabled
            && !isSessionSecuritySuspended
            && featureAccessProvider(.windowTabGroups)
            && windowService.hasAccessibilityPermission
    }

    var allowsWindowLayoutGroupRestore: Bool {
        guard !isSessionSecuritySuspended, !Task.isCancelled else { return false }
        return featureAccessProvider(.windowTabGroups)
            || (
                WorkspaceFeatureRecoveryContext.permits(.windowTabGroups)
                    && recoveryAccessProvider(.windowTabGroups)
            )
    }

    func beginSessionSecuritySuspension() {
        guard !isSessionSecuritySuspended else { return }
        isSessionSecuritySuspended = true
        stopRuntime()
    }

    func resumeAfterSessionSecurity() {
        isSessionSecuritySuspended = false
    }

    var showsTabStrip: Bool {
        isEnabled && settingsStore.settings.windowManagement.showsWindowTabStrip
    }

    var activeGroup: WindowTabGroup? {
        group(withID: activeGroupID)
    }

    func group(withID id: String?) -> WindowTabGroup? {
        guard let id else { return nil }
        return groups.first(where: { $0.id == id })
    }

    func member(withID memberID: String, in groupID: String) -> WindowTabGroupMember? {
        group(withID: groupID)?.members.first(where: { $0.id == memberID })
    }

    static func bundleIdentifiers(in groups: [WindowTabGroup]) -> Set<String> {
        Set(groups.flatMap(\.members).map(\.bundleIdentifier))
    }

    func refreshObservedBundleIdentifiers() {
        let identifiers = Self.bundleIdentifiers(in: groups)
        if observedBundleIdentifiers != identifiers {
            observedBundleIdentifiers = identifiers
            onObservedApplicationsChanged?()
        }
    }

    func isAvailable(_ member: WindowTabGroupMember) -> Bool {
        availableMemberIDs.contains(member.id)
    }

    func refreshAvailability() {
        availableMemberIDs = allowsRuntimeMutation
            ? windowService.availableMemberIDs(in: groups)
            : []
    }

    func markAvailable(_ members: [WindowTabGroupMember]) {
        availableMemberIDs.formUnion(members.map(\.id))
    }

    func markUnavailable(memberID: String) {
        availableMemberIDs.remove(memberID)
    }

    func reloadFromSettings() {
        groups = settingsStore.settings.windowManagement.windowTabGroups
        refreshObservedBundleIdentifiers()
        pruneContainerFrames()
        availableMemberIDs.formIntersection(Set(groups.flatMap(\.members).map(\.id)))
        let memberIDs = Set(groups.flatMap(\.members).map(\.id))
        closeIntentsByMemberID = closeIntentsByMemberID.filter {
            memberIDs.contains($0.key)
        }
        if !isEnabled {
            stopRuntime(revealsWindows: true)
        } else if let activeGroupID, group(withID: activeGroupID) == nil {
            self.activeGroupID = nil
            presentation = nil
        } else {
            refreshPresentation()
            if isRuntimeActive { scheduleSynchronization() }
        }
    }

    func clearStatus() {
        lastMessage = nil
        lastError = nil
        lastActivationResult = nil
    }
}
