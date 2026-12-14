import AppKit
import ApplicationServices
import CoreGraphics
import Foundation

struct WindowTabGroupUIQAMemberState: Codable {
    let memberID: String
    let windowID: UInt32?
    let axWindowNumber: Int?
    let elementWindowID: UInt32?
    let isMinimized: Bool?
    let frame: CodableRect?
    let visibleArea: Double?
    let isParked: Bool?
    let zOrderIndex: Int?
}

struct WindowTabGroupUIQAReceipt: Codable {
    let schemaVersion: Int
    let action: String
    let groupID: String
    let succeeded: Bool
    let message: String
    let selectedMemberID: String?
    let selectedWindowID: UInt32?
    let exactlyOneVisible: Bool
    let allMembersUnminimized: Bool
    let selectedOccupiesContainerSlot: Bool
    let inactiveMembersParked: Bool
    let materiallyVisibleMemberCount: Int
    let selectedIsFrontmost: Bool
    let activeGroupID: String?
    let hasPresentation: Bool
    let tabStripVisible: Bool
    let tabStripTrackingGeometry: Bool
    let tabStripFrame: CodableRect?
    let affectedMemberIDs: [String]
    let unavailableMemberIDs: [String]
    let failedMemberIDs: [String]
    let members: [WindowTabGroupUIQAMemberState]
}

struct WindowTabGroupUIQASeedReceipt: Codable {
    let schemaVersion: Int
    let bundleIdentifier: String
    let succeeded: Bool
    let message: String
    let groupID: String?
    let memberIDs: [String]
    let targetWindowIDs: [UInt32]
}

struct WindowTabGroupUIQAStateAssessment {
    let members: [WindowTabGroupUIQAMemberState]
    let selectedState: WindowTabGroupUIQAMemberState?
    let allMembersUnminimized: Bool
    let selectedOccupiesContainerSlot: Bool
    let inactiveMembersParked: Bool
    let materiallyVisibleMemberCount: Int
    let selectedIsFrontmost: Bool

    var exactlyOneVisible: Bool {
        !members.isEmpty &&
            allMembersUnminimized &&
            selectedOccupiesContainerSlot &&
            inactiveMembersParked &&
            materiallyVisibleMemberCount == 1 &&
            selectedIsFrontmost
    }
}

struct WindowTabGroupLayoutUIQAReceipt: Codable {
    let schemaVersion: Int
    let action: String
    let groupID: String
    let succeeded: Bool
    let message: String
    let snapshotID: String?
    let capturedWindowCount: Int
    let capturedGroupCount: Int
    let capturedIncludesWindowTabGroups: Bool
    let mutationSucceeded: Bool
    let groupAbsentAfterMutation: Bool
    let restoreSucceeded: Bool
    let restoredGroupPresent: Bool
    let memberIDsRestored: Bool
    let selectedMemberRestored: Bool
    let containerFrameRestored: Bool
    let displayRestored: Bool
    let spaceRestored: Bool
    let capturedSpaceReferenceAvailable: Bool
    let capturedSelectedMemberID: String?
    let restoredSelectedMemberID: String?
    let capturedSelectedFrame: CodableRect?
    let restoredSelectedFrame: CodableRect?
    let capturedPlacement: WindowTabGroupPlacement?
    let restoredPlacement: WindowTabGroupPlacement?
    let exactlyOneVisible: Bool
    let allMembersUnminimized: Bool
    let inactiveMembersParked: Bool
    let materiallyVisibleMemberCount: Int
    let selectedIsFrontmost: Bool
    let activeGroupID: String?
    let hasPresentation: Bool
    let tabStripVisible: Bool
    let tabStripAttached: Bool
    let tabStripFrame: CodableRect?
    let members: [WindowTabGroupUIQAMemberState]
}

