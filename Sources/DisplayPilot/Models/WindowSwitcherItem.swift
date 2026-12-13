import ApplicationServices
import CoreGraphics
import Foundation

enum WindowSwitcherPreviewFallbackReason: String, Equatable, Sendable {
    case permissionMissing
    case captureDeferredByBudget
    case minimized
    case windowReferenceMissing
    case identityChanged
    case captureFailedRetryable
    case captureUnsupported
    case privacyProtected
}

enum WindowSwitcherPreviewState: Equatable, Sendable {
    case pending
    case unavailable(WindowSwitcherPreviewFallbackReason)
    case captured
}

struct WindowSwitcherPreviewRequest: Equatable, Sendable {
    let itemID: String
    let windowID: CGWindowID
    let processIdentifier: pid_t
    let bundleIdentifier: String?
    let processGeneration: UInt64
    let sourceFrame: CGRect?
    let titleFingerprint: String?
    let isMinimized: Bool

    init(
        itemID: String,
        windowID: CGWindowID,
        processIdentifier: pid_t = 0,
        bundleIdentifier: String? = nil,
        processGeneration: UInt64 = 0,
        sourceFrame: CGRect? = nil,
        windowTitle: String? = nil,
        expectedTitleFingerprint: String? = nil,
        isMinimized: Bool = false
    ) {
        self.itemID = itemID
        self.windowID = windowID
        self.processIdentifier = processIdentifier
        self.bundleIdentifier = bundleIdentifier
        self.processGeneration = processGeneration
        self.sourceFrame = sourceFrame
        self.titleFingerprint = expectedTitleFingerprint ?? Self.captureTitleFingerprint(for: windowTitle)
        self.isMinimized = isMinimized
    }

    func capturePixelSize(maxPixelSize: CGSize) -> CGSize {
        Self.capturePixelSize(sourceFrame: sourceFrame, maxPixelSize: maxPixelSize)
    }

    static func capturePixelSize(sourceFrame: CGRect?, maxPixelSize: CGSize) -> CGSize {
        guard let sourceFrame,
              sourceFrame.width > 0,
              sourceFrame.height > 0,
              maxPixelSize.width > 0,
              maxPixelSize.height > 0
        else {
            return maxPixelSize
        }

        let aspectRatio = sourceFrame.width / sourceFrame.height
        let maxAspectRatio = maxPixelSize.width / maxPixelSize.height
        if aspectRatio > maxAspectRatio {
            return CGSize(width: maxPixelSize.width, height: maxPixelSize.width / aspectRatio)
        }

        return CGSize(width: maxPixelSize.height * aspectRatio, height: maxPixelSize.height)
    }

    static func titleFingerprint(for title: String?) -> String? {
        let normalized = WindowSwitcherWindowPresentationPolicy.normalizedTitle(title ?? "")
            .lowercased()
        guard !normalized.isEmpty else { return nil }
        return WindowRecoveryService.stableTitleHash(normalized)
    }

    static func captureTitleFingerprint(for title: String?) -> String {
        let normalized = WindowSwitcherWindowPresentationPolicy.normalizedTitle(title ?? "")
            .lowercased()
        // An absent title is still a meaningful ScreenCaptureKit identity. It
        // must not silently fall back to an unrelated AX display title.
        return WindowRecoveryService.stableTitleHash(normalized)
    }
}

struct WindowSwitcherItem: Identifiable, @unchecked Sendable {
    let id: String
    let processIdentifier: pid_t
    let bundleIdentifier: String?
    let processGeneration: UInt64
    let appName: String
    let windowTitle: String
    /// Privacy-safe title identity from the CG window snapshot used to bind a
    /// later ScreenCaptureKit result. The display title may be AX-enriched and
    /// legitimately differ for the same window.
    let captureTitleFingerprint: String?
    let windowID: CGWindowID?
    let displayID: String?
    let frame: CGRect?
    let isMinimized: Bool
    let isHidden: Bool
    let isFullscreen: Bool
    let isWindowlessApp: Bool
    let isFocusedWindow: Bool
    let isOnCurrentSpace: Bool
    let spaceDescription: String?
    let axApplication: AXUIElement?
    let axWindow: AXUIElement?
    var previewState: WindowSwitcherPreviewState

    init(
        id: String,
        processIdentifier: pid_t,
        bundleIdentifier: String?,
        processGeneration: UInt64 = 0,
        appName: String,
        windowTitle: String,
        captureTitleFingerprint: String? = nil,
        windowID: CGWindowID? = nil,
        displayID: String? = nil,
        frame: CGRect? = nil,
        isMinimized: Bool = false,
        isHidden: Bool = false,
        isFullscreen: Bool = false,
        isWindowlessApp: Bool = false,
        isFocusedWindow: Bool = false,
        isOnCurrentSpace: Bool = true,
        spaceDescription: String? = nil,
        axApplication: AXUIElement? = nil,
        axWindow: AXUIElement? = nil,
        previewState: WindowSwitcherPreviewState = .pending
    ) {
        self.id = id
        self.processIdentifier = processIdentifier
        self.bundleIdentifier = bundleIdentifier
        self.processGeneration = processGeneration
        self.appName = appName
        self.windowTitle = windowTitle
        self.captureTitleFingerprint = captureTitleFingerprint ??
            WindowSwitcherPreviewRequest.captureTitleFingerprint(for: windowTitle)
        self.windowID = windowID
        self.displayID = displayID
        self.frame = frame
        self.isMinimized = isMinimized
        self.isHidden = isHidden
        self.isFullscreen = isFullscreen
        self.isWindowlessApp = isWindowlessApp
        self.isFocusedWindow = isFocusedWindow
        self.isOnCurrentSpace = isOnCurrentSpace
        self.spaceDescription = spaceDescription
        self.axApplication = axApplication
        self.axWindow = axWindow
        self.previewState = previewState
    }

    var searchableText: String {
        "\(appName) \(windowTitle)".lowercased()
    }

    var displayTitle: String {
        windowTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? appName
            : windowTitle
    }

    func preservingPresentationIdentity(
        from refreshed: WindowSwitcherItem,
        previewState: WindowSwitcherPreviewState = .pending
    ) -> WindowSwitcherItem {
        WindowSwitcherItem(
            id: id,
            processIdentifier: refreshed.processIdentifier,
            bundleIdentifier: refreshed.bundleIdentifier,
            processGeneration: refreshed.processGeneration,
            appName: refreshed.appName,
            windowTitle: refreshed.windowTitle,
            captureTitleFingerprint: refreshed.captureTitleFingerprint,
            windowID: refreshed.windowID,
            displayID: refreshed.displayID,
            frame: refreshed.frame,
            isMinimized: refreshed.isMinimized,
            isHidden: refreshed.isHidden,
            isFullscreen: refreshed.isFullscreen,
            isWindowlessApp: refreshed.isWindowlessApp,
            isFocusedWindow: refreshed.isFocusedWindow,
            isOnCurrentSpace: refreshed.isOnCurrentSpace,
            spaceDescription: refreshed.spaceDescription,
            axApplication: refreshed.axApplication,
            axWindow: refreshed.axWindow,
            previewState: previewState
        )
    }
}
