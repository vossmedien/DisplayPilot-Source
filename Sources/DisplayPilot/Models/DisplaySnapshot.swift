import CoreGraphics
import Foundation

struct DisplayConnection: Identifiable, Equatable, Hashable, Sendable {
    let displayID: UInt32
    let persistentID: String?
    let frame: CGRect
    let isBuiltIn: Bool
    let isActive: Bool
    let isMirrored: Bool
    let hardwareIdentity: DisplayHardwareIdentity?

    init(
        displayID: UInt32,
        persistentID: String?,
        frame: CGRect,
        isBuiltIn: Bool,
        isActive: Bool,
        isMirrored: Bool,
        hardwareIdentity: DisplayHardwareIdentity? = nil
    ) {
        self.displayID = displayID
        self.persistentID = persistentID
        self.frame = frame
        self.isBuiltIn = isBuiltIn
        self.isActive = isActive
        self.isMirrored = isMirrored
        self.hardwareIdentity = hardwareIdentity
    }

    var id: String {
        key
    }

    var key: String {
        Self.key(displayID: displayID, persistentID: persistentID)
    }

    var isWorkspaceActive: Bool {
        isActive && !isMirrored
    }

    static func key(displayID: UInt32, persistentID: String?) -> String {
        persistentID ?? "display-\(displayID)"
    }

    static func key(for display: DimmableDisplay) -> String {
        key(displayID: display.id, persistentID: display.persistentID)
    }
}

/// A connected external display that macOS keeps identifiable but reports as
/// offline after a software disconnect. System Settings no longer lists it, so
/// DisplayPilot has to offer the way back.
struct DisabledDisplay: Identifiable, Equatable, Hashable, Sendable {
    let displayID: UInt32
    let hardwareIdentity: DisplayHardwareIdentity

    var id: String {
        "disabled-\(displayID)"
    }

    var knownIdentity: DisplayIdentity? {
        DisplayIdentity.identity(forVendorID: hardwareIdentity.vendorID, productID: hardwareIdentity.productID)
    }
}

struct DisplaySnapshot: Equatable, Sendable {
    let state: DisplayLayoutState
    let currentCommand: String
    let capturedAt: Date
    let displays: [DisplayConnection]
    /// Kept apart from `displays`: layout, preset and convergence decisions
    /// only ever consider online displays.
    let disabledDisplays: [DisabledDisplay]

    init(
        state: DisplayLayoutState,
        currentCommand: String,
        capturedAt: Date,
        displays: [DisplayConnection] = [],
        disabledDisplays: [DisabledDisplay] = []
    ) {
        self.state = state
        self.currentCommand = currentCommand
        self.capturedAt = capturedAt
        self.displays = displays
        self.disabledDisplays = disabledDisplays
    }

    /// Equality without `capturedAt`, which differs on every snapshot.
    func hasSameLayout(as other: DisplaySnapshot) -> Bool {
        state == other.state && displays == other.displays && disabledDisplays == other.disabledDisplays
    }

    var activeExternalDisplayKeys: Set<String> {
        Set(displays.filter { !$0.isBuiltIn && $0.isWorkspaceActive }.map(\.key))
    }

    var onlineExternalDisplayKeys: Set<String> {
        Set(displays.filter { !$0.isBuiltIn }.map(\.key))
    }

    var onlineDisplayKeys: Set<String> {
        Set(displays.map(\.key))
    }

    var activeWorkspaceDisplayIDs: Set<UInt32> {
        Set(displays.filter(\.isWorkspaceActive).map(\.displayID))
    }

    var activeDisplayIDs: Set<UInt32> {
        Set(displays.filter(\.isActive).map(\.displayID))
    }

    var hasMirroredDisplays: Bool {
        displays.contains { $0.isMirrored }
    }

    var hasNonOverlappingWorkspaceFrames: Bool {
        let activeFrames = displays.filter(\.isWorkspaceActive).map(\.frame)
        for firstIndex in activeFrames.indices {
            for secondIndex in activeFrames.indices where secondIndex > firstIndex {
                if activeFrames[firstIndex].intersection(activeFrames[secondIndex]).isEmpty == false {
                    return false
                }
            }
        }
        return true
    }

    var isAllConnectedDisplaysExtended: Bool {
        guard !displays.isEmpty else {
            return false
        }

        return displays.allSatisfy { display in
            display.isActive && !display.isMirrored
        } && hasNonOverlappingWorkspaceFrames
    }

}

extension DisplaySnapshot {
    static let empty = DisplaySnapshot(
        state: .unknown,
        currentCommand: "",
        capturedAt: .distantPast
    )
}
