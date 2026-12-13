import AppKit
import ApplicationServices
import Foundation

extension WindowRecoveryService {
    func recoverWindows() throws -> WindowRecoveryResult {
        try recoverWindows(targetDisplayID: nil)
    }

    func recoverWindows(targetDisplayID: UInt32?) throws -> WindowRecoveryResult {
        guard isAccessibilityTrusted(prompt: true) else {
            throw WindowRecoveryError.accessibilityPermissionRequired
        }

        let screens = NSScreen.screens
        let targetScreen = targetDisplayID.flatMap { Self.screen(matching: String($0), screens: screens) }
        let targetFrame = targetScreen?.visibleFrame ?? NSScreen.main?.visibleFrame ?? screens.first?.visibleFrame ?? .zero
        let visibleFrames = screens.map { screen in
            screen.visibleFrame.insetBy(dx: -32, dy: -32)
        }

        var inspected = 0
        var moved = 0
        var nextRestorePoints: [WindowRestorePoint] = []

        for app in NSWorkspace.shared.runningApplications {
            guard app.processIdentifier != ProcessInfo.processInfo.processIdentifier,
                  app.activationPolicy == .regular || app.activationPolicy == .accessory
            else {
                continue
            }

            let appElement = AXUIElementCreateApplication(app.processIdentifier)
            let windows = copyWindows(from: appElement)

            for window in windows {
                guard !isMinimized(window),
                      let frame = frame(of: window)
                else {
                    continue
                }

                inspected += 1

                let isOutsideTargetDisplay = targetDisplayID.map { displayID in
                    Self.bestScreen(for: frame, screens: screens)?.displayDirectID != displayID
                } ?? false

                if (Self.shouldRecover(frame, visibleFrames: visibleFrames) || isOutsideTargetDisplay),
                   move(window, from: frame, into: targetFrame, index: moved) {
                    nextRestorePoints.append(WindowRestorePoint(window: window, originalFrame: frame))
                    moved += 1
                }
            }
        }

        restorePoints = nextRestorePoints
        return WindowRecoveryResult(movedWindows: moved, inspectedWindows: inspected)
    }

    func restoreWindows() throws -> WindowRestoreResult {
        guard isAccessibilityTrusted(prompt: true) else {
            throw WindowRecoveryError.accessibilityPermissionRequired
        }

        var restored = 0
        var missing = 0

        for restorePoint in restorePoints {
            guard frame(of: restorePoint.window) != nil else {
                missing += 1
                continue
            }

            if apply(frame: restorePoint.originalFrame, to: restorePoint.window) {
                restored += 1
            } else {
                missing += 1
            }
        }

        restorePoints.removeAll()
        return WindowRestoreResult(restoredWindows: restored, missingWindows: missing)
    }
}
