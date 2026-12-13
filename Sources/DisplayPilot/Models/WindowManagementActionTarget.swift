import AppKit
import ApplicationServices
import CoreGraphics
import Foundation

struct WindowActionTarget: Equatable, Sendable {
    let windowID: CGWindowID
    let processIdentifier: pid_t
    let bundleIdentifier: String
    let processGeneration: UInt64
    let titleFingerprint: String
    let frameFingerprint: CGRect
    let applicationName: String
    let windowTitle: String

    var displayTitle: String {
        let trimmedTitle = windowTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmedTitle.isEmpty ? applicationName : trimmedTitle
    }

    init?(
        windowID: CGWindowID,
        processIdentifier: pid_t,
        bundleIdentifier: String?,
        processGeneration: UInt64,
        frame: CGRect,
        applicationName: String,
        windowTitle: String
    ) {
        let normalizedBundleIdentifier = bundleIdentifier?
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased() ?? ""
        guard windowID > 0,
              processIdentifier > 0,
              processGeneration > 0,
              !normalizedBundleIdentifier.isEmpty,
              frame.width > 0,
              frame.height > 0,
              frame.width.isFinite,
              frame.height.isFinite
        else { return nil }

        self.windowID = windowID
        self.processIdentifier = processIdentifier
        self.bundleIdentifier = normalizedBundleIdentifier
        self.processGeneration = processGeneration
        self.titleFingerprint = WindowRecoveryService.stableTitleHash(
            Self.normalizedTitle(windowTitle)
        )
        self.frameFingerprint = WindowRecoveryService.pixelAlignedFrame(frame)
        self.applicationName = applicationName
        self.windowTitle = windowTitle
    }

    init?(item: WindowSwitcherItem) {
        guard let windowID = item.windowID,
              let frame = item.frame
        else { return nil }
        self.init(
            windowID: windowID,
            processIdentifier: item.processIdentifier,
            bundleIdentifier: item.bundleIdentifier,
            processGeneration: item.processGeneration,
            frame: frame,
            applicationName: item.appName,
            windowTitle: item.windowTitle
        )
    }

    private static func normalizedTitle(_ title: String) -> String {
        title.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }
}

enum WindowTargetStateAction: String, CaseIterable, Identifiable, Sendable {
    case minimize
    case restore
    case enterFullscreen
    case exitFullscreen

    var id: String { rawValue }

    var desiredMinimizedState: Bool? {
        switch self {
        case .minimize:
            true
        case .restore:
            false
        case .enterFullscreen, .exitFullscreen:
            nil
        }
    }

    var desiredFullscreenState: Bool? {
        switch self {
        case .enterFullscreen:
            true
        case .exitFullscreen:
            false
        case .minimize, .restore:
            nil
        }
    }

    var title: String {
        switch self {
        case .minimize:
            L10n.string("windows.target.state.minimize", "Fenster minimieren")
        case .restore:
            L10n.string("windows.target.state.restore", "Fenster wiederherstellen")
        case .enterFullscreen:
            L10n.string("windows.target.state.enterFullscreen", "Vollbild aktivieren")
        case .exitFullscreen:
            L10n.string("windows.target.state.exitFullscreen", "Vollbild beenden")
        }
    }

    var help: String {
        switch self {
        case .minimize:
            L10n.string(
                "windows.target.state.minimize.help",
                "Minimiert genau das im HUD ausgewählte Fenster."
            )
        case .restore:
            L10n.string(
                "windows.target.state.restore.help",
                "Stellt genau das im HUD ausgewählte minimierte Fenster wieder her."
            )
        case .enterFullscreen:
            L10n.string(
                "windows.target.state.enterFullscreen.help",
                "Aktiviert Vollbild für genau das im HUD ausgewählte Fenster."
            )
        case .exitFullscreen:
            L10n.string(
                "windows.target.state.exitFullscreen.help",
                "Beendet Vollbild für genau das im HUD ausgewählte Fenster."
            )
        }
    }

    var symbolName: String {
        switch self {
        case .minimize:
            "minus.rectangle"
        case .restore:
            "macwindow"
        case .enterFullscreen:
            "arrow.up.left.and.arrow.down.right"
        case .exitFullscreen:
            "arrow.down.right.and.arrow.up.left"
        }
    }

    func successMessage(targetTitle: String) -> String {
        switch self {
        case .minimize:
            L10n.format("windows.target.state.minimize.done", "Minimiert: %@.", targetTitle)
        case .restore:
            L10n.format("windows.target.state.restore.done", "Wiederhergestellt: %@.", targetTitle)
        case .enterFullscreen:
            L10n.format("windows.target.state.enterFullscreen.done", "Vollbild aktiviert: %@.", targetTitle)
        case .exitFullscreen:
            L10n.format("windows.target.state.exitFullscreen.done", "Vollbild beendet: %@.", targetTitle)
        }
    }
}

struct WindowTargetCandidate: Equatable, Sendable {
    let target: WindowActionTarget
    let stackingIndex: Int
    let isStandardWindow: Bool
    let isTitleBarHit: Bool
    let isDisplayPilotOverlay: Bool
}

struct ResolvedWindowActionTarget {
    let target: WindowActionTarget
    let window: AXUIElement
}
