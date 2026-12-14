import AppKit
import ApplicationServices
import Foundation

enum WindowRecoveryError: LocalizedError {
    case accessibilityPermissionRequired
    case targetUnavailable
    case targetIdentityChanged
    case geometryNotApplied

    var errorDescription: String? {
        switch self {
        case .accessibilityPermissionRequired:
            L10n.string(
                "windows.accessibilityRequired",
                "Bedienungshilfen-Zugriff ist erforderlich. Falls DisplayPilot bereits erlaubt ist, entferne den Eintrag einmal und füge die aktuelle App erneut hinzu."
            )
        case .targetUnavailable:
            L10n.string(
                "windows.target.unavailable",
                "Das ausgewählte Fenster ist nicht mehr verfügbar."
            )
        case .targetIdentityChanged:
            L10n.string(
                "windows.target.identityChanged",
                "Das ausgewählte Fenster hat sich geändert. Bitte wähle es erneut aus."
            )
        case .geometryNotApplied:
            L10n.string(
                "windows.target.geometryNotApplied",
                "Das Fensterziel konnte die angeforderte Position oder Größe nicht zuverlässig übernehmen."
            )
        }
    }
}

@MainActor
final class WindowRecoveryService {
    static let shared = WindowRecoveryService()

    struct PreparedFocusedWindow {
        let processIdentifier: pid_t
        let bundleIdentifier: String
        let processGeneration: UInt64
        let window: AXUIElement
    }

    struct WindowRestorePoint {
        let id = UUID()
        let window: AXUIElement
        let originalFrame: CGRect
        let target: WindowActionTarget?

        init(
            window: AXUIElement,
            originalFrame: CGRect,
            target: WindowActionTarget? = nil
        ) {
            self.window = window
            self.originalFrame = originalFrame
            self.target = target
        }
    }

    let settingsStore: DisplayPilotSettingsStore
    let windowSpaceController: any WindowSpaceControlling
    var restorePoints: [WindowRestorePoint] = []
    // Keep the last few explicit window operations. A single restore point made
    // Undo stop after one snap, even when the user had made several deliberate
    // changes to the same window.
    var focusedWindowRestorePoints: [WindowRestorePoint] = []
    static let maximumFocusedWindowRestorePoints = 20
    private(set) var preparedFocusedApplicationPID: Int32?
    var preparedFocusedWindow: PreparedFocusedWindow?

    init(
        settingsStore: DisplayPilotSettingsStore = .shared,
        windowSpaceController: any WindowSpaceControlling = SkyLightWindowSpaceController()
    ) {
        self.settingsStore = settingsStore
        self.windowSpaceController = windowSpaceController
    }

    var restorableWindowCount: Int {
        restorePoints.count
    }

    func prepareFocusedApplication(processIdentifier: Int32?) {
        preparedFocusedApplicationPID = processIdentifier
        preparedFocusedWindow = processIdentifier.flatMap {
            capturePreparedFocusedWindow(processIdentifier: $0)
        }
    }

    func focusedWindowFrame() -> CGRect? {
        guard isAccessibilityTrusted(prompt: false),
              let window = focusedWindow()
        else {
            return nil
        }

        return frame(of: window)
    }

    func hasAccessibilityPermission(prompt: Bool) -> Bool {
        isAccessibilityTrusted(prompt: prompt)
    }

    func snapFocusedWindow(_ action: WindowSnapAction) throws -> WindowSnapResult {
        guard isAccessibilityTrusted(prompt: true) else {
            throw WindowRecoveryError.accessibilityPermissionRequired
        }

        guard let window = focusedWindow(),
              let currentFrame = frame(of: window),
              let targetFrame = Self.snapFrame(
                for: action,
                currentFrame: currentFrame,
                screens: NSScreen.screens,
                snapSpacing: settingsStore.settings.windowManagement.effectiveSnapSpacing
              )
        else {
            return WindowSnapResult(action: action, didMove: false)
        }

        let didMove = apply(frame: targetFrame, to: window)
        recordFocusedWindowChange(window: window, originalFrame: currentFrame, didMove: didMove)
        return WindowSnapResult(action: action, didMove: didMove)
    }

    func moveFocusedWindow(toDisplayID displayID: String) throws -> WindowMoveResult {
        guard isAccessibilityTrusted(prompt: true) else {
            throw WindowRecoveryError.accessibilityPermissionRequired
        }

        guard let window = focusedWindow(),
              let currentFrame = frame(of: window),
              let currentScreen = Self.bestScreen(for: currentFrame),
              let targetScreen = Self.screen(matching: displayID)
        else {
            return WindowMoveResult(displayID: displayID, didMove: false)
        }

        let targetFrame = Self.moveFrame(
            currentFrame: currentFrame,
            fromVisibleFrame: currentScreen.visibleFrame,
            toVisibleFrame: targetScreen.visibleFrame
        )
        let didMove = apply(frame: targetFrame, to: window)
        recordFocusedWindowChange(window: window, originalFrame: currentFrame, didMove: didMove)
        return WindowMoveResult(displayID: displayID, didMove: didMove)
    }

}
