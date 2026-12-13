import AppKit
import Foundation

enum WindowSwitcherLoadingPhase: Equatable, Sendable {
    case idle
    case fastIndexing
    case enriching
}

@MainActor
final class WindowSwitcherPreviewCellModel: ObservableObject, Identifiable {
    let id: String
    @Published private(set) var preview: NSImage?
    @Published private(set) var state: WindowSwitcherPreviewState

    init(id: String, preview: NSImage? = nil, state: WindowSwitcherPreviewState = .pending) {
        self.id = id
        self.preview = preview
        self.state = state
    }

    func update(preview: NSImage?, state: WindowSwitcherPreviewState) {
        guard self.preview !== preview || self.state != state else {
            return
        }
        self.preview = preview
        self.state = state
    }
}

struct WindowSwitcherPreviewCacheKey: Hashable {
    let windowID: CGWindowID
    let processIdentifier: pid_t
    let bundleIdentifier: String
    let processGeneration: UInt64

    var identity: WindowSwitcherPreviewIdentityKey {
        WindowSwitcherPreviewIdentityKey(
            windowID: windowID,
            processIdentifier: processIdentifier,
            bundleIdentifier: bundleIdentifier,
            processGeneration: processGeneration
        )
    }

    init?(item: WindowSwitcherItem) {
        guard let windowID = item.windowID else {
            return nil
        }

        self.windowID = windowID
        processIdentifier = item.processIdentifier
        bundleIdentifier = item.bundleIdentifier?.lowercased() ?? ""
        processGeneration = item.processGeneration
    }
}

struct WindowSwitcherPreviewIdentityKey: Hashable {
    let windowID: CGWindowID
    let processIdentifier: pid_t
    let bundleIdentifier: String
    let processGeneration: UInt64
}

struct WindowSwitcherPresentationItem: Identifiable, Equatable {
    let id: String
    let processIdentifier: pid_t
    let bundleIdentifier: String?
    let appName: String
    let windowTitle: String
    let windowID: CGWindowID?
    let displayID: String?
    let frame: CGRect?
    let layoutFrame: CGRect?
    let isMinimized: Bool
    let isHidden: Bool
    let isFullscreen: Bool
    let isWindowlessApp: Bool
    let isFocusedWindow: Bool
    let isOnCurrentSpace: Bool
    let spaceDescription: String?
    let privacyProtectionMode: PrivacyProtectionMode?
    let privacyReasonID: String?
    let previewCell: WindowSwitcherPreviewCellModel

    init(
        item: WindowSwitcherItem,
        previewCell: WindowSwitcherPreviewCellModel,
        privacyDecision: PrivacyGuardDecision = .allow,
        layoutFrame: CGRect? = nil,
        previewSize: CGSize? = nil
    ) {
        id = item.id
        processIdentifier = item.processIdentifier
        bundleIdentifier = item.bundleIdentifier
        appName = item.appName
        switch privacyDecision {
        case .allow:
            windowTitle = item.windowTitle
            privacyProtectionMode = nil
            privacyReasonID = nil
        case .protect(let mode, let reasonID):
            windowTitle = L10n.string("privacyGuard.protectedWindow", "Geschütztes Fenster")
            privacyProtectionMode = mode
            privacyReasonID = reasonID
        }
        windowID = item.windowID
        displayID = item.displayID
        frame = item.frame
        self.layoutFrame = Self.resolvedLayoutFrame(
            indexedFrame: layoutFrame ?? item.frame,
            previewSize: previewSize
        )
        isMinimized = item.isMinimized
        isHidden = item.isHidden
        isFullscreen = item.isFullscreen
        isWindowlessApp = item.isWindowlessApp
        isFocusedWindow = item.isFocusedWindow
        isOnCurrentSpace = item.isOnCurrentSpace
        spaceDescription = item.spaceDescription
        self.previewCell = previewCell
    }

    var displayTitle: String {
        windowTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? appName
            : windowTitle
    }

    static func resolvedLayoutFrame(
        indexedFrame: CGRect?,
        previewSize: CGSize?
    ) -> CGRect? {
        guard let indexedFrame,
              indexedFrame.width > 0,
              indexedFrame.height > 0,
              indexedFrame.width.isFinite,
              indexedFrame.height.isFinite,
              let previewSize,
              previewSize.width > 0,
              previewSize.height > 0,
              previewSize.width.isFinite,
              previewSize.height.isFinite
        else { return indexedFrame }

        let indexedAspect = indexedFrame.width / indexedFrame.height
        let previewAspect = previewSize.width / previewSize.height
        guard abs(previewAspect / indexedAspect - 1) > 0.025 else {
            return indexedFrame
        }
        return CGRect(
            origin: indexedFrame.origin,
            size: CGSize(
                width: indexedFrame.height * previewAspect,
                height: indexedFrame.height
            )
        )
    }

    static func == (lhs: WindowSwitcherPresentationItem, rhs: WindowSwitcherPresentationItem) -> Bool {
        lhs.id == rhs.id &&
            lhs.appName == rhs.appName &&
            lhs.windowTitle == rhs.windowTitle &&
            lhs.displayID == rhs.displayID &&
            lhs.frame == rhs.frame &&
            lhs.layoutFrame == rhs.layoutFrame &&
            lhs.isMinimized == rhs.isMinimized &&
            lhs.isHidden == rhs.isHidden &&
            lhs.isFullscreen == rhs.isFullscreen &&
            lhs.isWindowlessApp == rhs.isWindowlessApp &&
            lhs.isFocusedWindow == rhs.isFocusedWindow &&
            lhs.isOnCurrentSpace == rhs.isOnCurrentSpace &&
            lhs.spaceDescription == rhs.spaceDescription &&
            lhs.privacyProtectionMode == rhs.privacyProtectionMode &&
            lhs.privacyReasonID == rhs.privacyReasonID
    }
}

struct WindowSwitcherPresentationState: Equatable {
    var settings: WindowSwitcherSettings
    var items: [WindowSwitcherPresentationItem]
    var selectedIndex: Int
    var searchQuery: String
    var loadingPhase: WindowSwitcherLoadingPhase
    var layoutItemCount: Int
    var scopeBadges: [WindowSwitcherScopeBadge]
    var hasLivePreviewPermission: Bool
    var lastError: String?
    var exclusionNoticeMessage: String?
    var customSnapPresets: [WindowSnapPreset]
    var allowsWindowManagementActions: Bool

    static let empty = WindowSwitcherPresentationState(
        settings: WindowSwitcherSettings(),
        items: [],
        selectedIndex: 0,
        searchQuery: "",
        loadingPhase: .idle,
        layoutItemCount: 10,
        scopeBadges: [],
        hasLivePreviewPermission: false,
        lastError: nil,
        exclusionNoticeMessage: nil,
        customSnapPresets: [],
        allowsWindowManagementActions: true
    )

    var isLoading: Bool {
        loadingPhase == .fastIndexing
    }

    var selectedItem: WindowSwitcherPresentationItem? {
        guard items.indices.contains(selectedIndex) else {
            return items.first
        }

        return items[selectedIndex]
    }
}

@MainActor
final class WindowSwitcherPresentationStore: ObservableObject {
    @Published private(set) var state = WindowSwitcherPresentationState.empty

    func update(_ state: WindowSwitcherPresentationState) {
        if self.state != state {
            self.state = state
        }
    }
}
