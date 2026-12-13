import AppKit
import ApplicationServices
import Foundation

struct WindowTabGroupLiveWindow {
    let target: WindowActionTarget
    let window: AXUIElement
    let frame: CGRect
    let slotIndex: Int
}

struct WindowTabGroupActivationResult: Equatable, Sendable {
    let target: WindowActionTarget
    let appliedFrame: CGRect
    let placement: WindowTabGroupPlacement
    let visibility: WindowTabGroupVisibilityResult
}

struct WindowTabGroupVisibilityResult: Equatable, Sendable {
    var affectedMemberIDs: Set<String> = []
    var unavailableMemberIDs: Set<String> = []
    var failedMemberIDs: Set<String> = []
    var movedBetweenSpaces = 0
    var unresolvedSpaces = 0

    var succeeded: Bool {
        failedMemberIDs.isEmpty
    }
}

struct WindowTabGroupRuntimeIdentity: Equatable, Hashable, Sendable {
    let windowID: CGWindowID
    let processIdentifier: pid_t
    let processGeneration: UInt64

    init(_ target: WindowActionTarget) {
        windowID = target.windowID
        processIdentifier = target.processIdentifier
        processGeneration = target.processGeneration
    }

    func matches(_ target: WindowActionTarget) -> Bool {
        windowID == target.windowID &&
            processIdentifier == target.processIdentifier &&
            processGeneration == target.processGeneration
    }
}

struct WindowTabGroupFocusOutcome: Equatable, Sendable {
    let identity: WindowTabGroupRuntimeIdentity
    let succeeded: Bool
}

enum WindowTabGroupGeometryUpdateMode: Equatable, Sendable {
    case interactive
    case settled
}

struct WindowTabGroupGeometryUpdateResult: Equatable, Sendable {
    let placement: WindowTabGroupPlacement
    let frame: CGRect
    let changedMemberCount: Int
    let failedMemberIDs: Set<String>

    var succeeded: Bool { failedMemberIDs.isEmpty }
}

enum WindowTabGroupSelectionFramePolicy {
    static func desiredFrame(
        outgoingFrame: CGRect?,
        persistedFrame: CGRect?,
        selectedFrame: CGRect
    ) -> CGRect {
        outgoingFrame ?? persistedFrame ?? selectedFrame
    }
}

enum WindowTabGroupWindowError: LocalizedError, Equatable {
    case accessibilityRequired
    case windowUnavailable
    case geometryRejected
    case activationFailed
    case visibilityRejected
    case closeRejected

    var errorDescription: String? {
        switch self {
        case .accessibilityRequired:
            L10n.string("windows.tabGroups.error.accessibility", "Fenstergruppen benötigen Bedienungshilfen-Zugriff.")
        case .windowUnavailable:
            L10n.string("windows.tabGroups.error.unavailable", "Dieses Gruppenfenster ist momentan nicht verfügbar.")
        case .geometryRejected:
            L10n.string("windows.tabGroups.error.geometry", "Die App hat Position oder Größe des Fensters nicht bestätigt.")
        case .activationFailed:
            L10n.string("windows.tabGroups.error.activation", "Das Gruppenfenster konnte nicht aktiviert werden.")
        case .visibilityRejected:
            L10n.string(
                "windows.tabGroups.error.visibility",
                "Der Fensterstapel konnte nicht zuverlässig als gemeinsame Box angeordnet werden."
            )
        case .closeRejected:
            L10n.string(
                "windows.tabGroups.error.close",
                "Das Fenster konnte nicht über seine native Schließen-Aktion geschlossen werden."
            )
        }
    }
}

@MainActor
protocol WindowTabGroupWindowManaging: AnyObject {
    var onFocusOutcome: (@MainActor (WindowTabGroupFocusOutcome) -> Void)? { get set }
    var hasAccessibilityPermission: Bool { get }
    func member(for target: WindowActionTarget) -> WindowTabGroupMember?
    func cachedMember(
        for target: WindowActionTarget,
        in groups: [WindowTabGroup]
    ) -> WindowTabGroupMember?
    /// Whether this member is bound to a live window in the current runtime.
    func hasRuntimeIdentity(_ member: WindowTabGroupMember) -> Bool
    /// Whether the member's window is currently composited on screen (not
    /// minimized, hidden or on another Space).
    func isOnScreen(_ member: WindowTabGroupMember) -> Bool
    func focusedTarget() -> WindowActionTarget?
    func frontmostMember(in group: WindowTabGroup) -> WindowTabGroupMember?
    func resolve(_ member: WindowTabGroupMember) -> WindowTabGroupLiveWindow?
    func cachedDisplayTitle(for member: WindowTabGroupMember) -> String?
    func availableMemberIDs(in groups: [WindowTabGroup]) -> Set<String>
    func placement(for member: WindowTabGroupMember) -> WindowTabGroupPlacement?
    func activate(
        _ member: WindowTabGroupMember,
        in group: WindowTabGroup,
        placement: WindowTabGroupPlacement?
    ) async throws -> WindowTabGroupActivationResult
    func activateSelection(
        _ member: WindowTabGroupMember,
        from previousMember: WindowTabGroupMember?,
        in group: WindowTabGroup
    ) async throws -> WindowTabGroupActivationResult
    func synchronize(_ group: WindowTabGroup) async throws -> WindowTabGroupActivationResult
    func updateGeometry(
        of selected: WindowTabGroupMember,
        in group: WindowTabGroup,
        mode: WindowTabGroupGeometryUpdateMode
    ) -> WindowTabGroupGeometryUpdateResult?
    func requestClose(_ member: WindowTabGroupMember) async throws
    func reveal(_ members: [WindowTabGroupMember]) async -> WindowTabGroupVisibilityResult
    func positionDetached(_ member: WindowTabGroupMember, near point: CGPoint) async -> Bool
    func runningProcessIdentifiers(for bundleIdentifiers: Set<String>) -> Set<pid_t>
    func cancelPendingAXTransactions()
}

extension WindowTabGroupWindowManaging {
    func cachedDisplayTitle(for member: WindowTabGroupMember) -> String? { nil }
    func cancelPendingAXTransactions() {}
}
