import AppKit
import ApplicationServices
import Foundation

extension WindowRecoveryService {
    struct CapturedWindow {
        let title: String?
        let frame: CGRect
        let screen: NSScreen
        let spaceReference: WindowSpaceReference?
    }

    func captureLayout(named name: String) throws -> WindowLayoutSnapshot {
        guard isAccessibilityTrusted(prompt: true) else {
            throw WindowRecoveryError.accessibilityPermissionRequired
        }

        let windowItems = NSWorkspace.shared.runningApplications.flatMap { app -> [WindowLayoutItem] in
            guard app.processIdentifier != ProcessInfo.processInfo.processIdentifier,
                  app.activationPolicy == .regular || app.activationPolicy == .accessory,
                  let bundleIdentifier = app.bundleIdentifier
            else {
                return []
            }

            let appElement = AXUIElementCreateApplication(app.processIdentifier)
            let capturedWindows = copyWindows(from: appElement).compactMap { window -> CapturedWindow? in
                guard !isMinimized(window),
                      let frame = frame(of: window),
                      !frame.isEmpty,
                      let screen = Self.bestScreen(for: frame)
                else {
                    return nil
                }

                return CapturedWindow(
                    title: copyString(window, attribute: kAXTitleAttribute),
                    frame: frame,
                    screen: screen,
                    spaceReference: windowSpaceController
                        .windowID(for: window)
                        .flatMap(windowSpaceController.spaceReference(for:))
                )
            }

            return capturedWindows.enumerated().map { index, capturedWindow in
                WindowLayoutItem(
                    appBundleIdentifier: bundleIdentifier,
                    appName: app.localizedName,
                    titleHash: capturedWindow.title.map(Self.stableTitleHash(_:)),
                    appWindowSlotIndex: index,
                    normalizedFrame: Self.normalizedFrame(
                        capturedWindow.frame,
                        in: capturedWindow.screen.visibleFrame
                    ),
                    displayID: capturedWindow.screen.displayPersistentID,
                    spaceReference: capturedWindow.spaceReference,
                    restorationPolicy: .restoreClosestDisplay
                )
            }
        }

        return WindowLayoutSnapshot(
            name: name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                ? L10n.string("windows.layout.untitled", "Fensterlayout")
                : name,
            windows: windowItems
        )
    }
}
