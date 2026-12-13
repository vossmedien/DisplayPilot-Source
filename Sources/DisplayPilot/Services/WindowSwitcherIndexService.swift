import AppKit
import ApplicationServices
import CoreGraphics
import Foundation

final class WindowSwitcherIndexService: WindowIndexing, WindowSwitcherEnriching,
    WindowSwitcherCompleteIndexWorking, WindowSwitcherEnrichmentWorking, @unchecked Sendable {
    nonisolated private static let messagingTimeout: Float = 0.1
    private let permissionChecker: PermissionChecking
    private let currentProcessID = ProcessInfo.processInfo.processIdentifier

    init(permissionChecker: PermissionChecking = SystemPermissionChecker()) {
        self.permissionChecker = permissionChecker
    }

    nonisolated func indexWindows() -> [WindowSwitcherItem] {
        let processSnapshot = WindowSwitcherIndexProcessSnapshot.current()
        let applications = processSnapshot.applications
        let generations = processSnapshot.generations
        let frontmostPID = processSnapshot.frontmostProcessIdentifier
        let focusedFingerprint = focusedWindowFingerprint(frontmostPID: frontmostPID)
        let cgWindows = CGWindowInfo.snapshot()
        let stackRankByWindowID = Dictionary(
            cgWindows.enumerated().map { index, window in
                (window.windowID, index)
            },
            uniquingKeysWith: { firstRank, _ in firstRank }
        )
        let visibleOwnerPIDByWindowID = Dictionary(
            cgWindows.map { ($0.windowID, $0.processIdentifier) },
            uniquingKeysWith: { firstOwner, _ in firstOwner }
        )

        let indexedItems = applications.flatMap { application -> [WindowSwitcherItem] in
            guard shouldIndex(application) else {
                return []
            }

            let axApplication = AXUIElementCreateApplication(application.processIdentifier)
            AXUIElementSetMessagingTimeout(axApplication, Self.messagingTimeout)
            let windows = copyWindows(from: axApplication)
            windows.forEach { AXUIElementSetMessagingTimeout($0, Self.messagingTimeout) }
            if windows.isEmpty {
                return [
                    WindowSwitcherItem(
                        id: "app-\(application.processIdentifier)",
                        processIdentifier: application.processIdentifier,
                        bundleIdentifier: application.bundleIdentifier,
                        processGeneration: generations[application.processIdentifier] ?? 0,
                        appName: application.localizedName ?? application.bundleIdentifier ?? L10n.string("windowSwitcher.unknownApp", "Unbekannte App"),
                        windowTitle: "",
                        isHidden: application.isHidden,
                        isWindowlessApp: true,
                        axApplication: axApplication
                    )
                ]
            }
            let switchableWindows = windows.filter {
                WindowSwitcherWindowPresentationPolicy.includes(
                    frame: AXWindowHelpers.frame(of: $0)
                )
            }

            return switchableWindows.enumerated().compactMap { index, window in
                let title = WindowSwitcherWindowPresentationPolicy.normalizedTitle(
                    AXWindowHelpers.copyString(window, attribute: kAXTitleAttribute) ?? ""
                )
                let frame = AXWindowHelpers.frame(of: window)
                let isMinimized = AXWindowHelpers.bool(window, attribute: kAXMinimizedAttribute)
                let cgWindow = matchCGWindow(
                    title: title,
                    frame: frame,
                    processIdentifier: application.processIdentifier,
                    in: cgWindows
                )
                let windowID = cgWindow?.windowID ?? WindowSwitcherAXWindowNumberValidator.resolvedWindowID(
                    axWindowNumber: AXWindowHelpers.integer(window, attribute: "AXWindowNumber"),
                    axWindow: window,
                    processIdentifier: application.processIdentifier,
                    visibleOwnerPIDByWindowID: visibleOwnerPIDByWindowID
                )
                let displayID = frame.flatMap { NSScreen.displayPilotBestScreen(for: $0)?.displayPilotPersistentID }
                let fingerprint = WindowSwitcherWindowFingerprint(
                    processIdentifier: application.processIdentifier,
                    title: title,
                    frame: frame
                )

                return WindowSwitcherItem(
                    id: windowID.map { "cg-\($0)" } ?? "ax-\(application.processIdentifier)-\(index)-\(fingerprint.stableKey)",
                    processIdentifier: application.processIdentifier,
                    bundleIdentifier: application.bundleIdentifier,
                    processGeneration: generations[application.processIdentifier] ?? 0,
                    appName: application.localizedName ?? application.bundleIdentifier ?? L10n.string("windowSwitcher.unknownApp", "Unbekannte App"),
                    windowTitle: title,
                    captureTitleFingerprint: cgWindow.map {
                        WindowSwitcherPreviewRequest.captureTitleFingerprint(for: $0.title)
                    },
                    windowID: windowID,
                    displayID: displayID,
                    frame: frame,
                    isMinimized: isMinimized,
                    isHidden: application.isHidden,
                    isFullscreen: AXWindowHelpers.bool(window, attribute: "AXFullScreen"),
                    isFocusedWindow: focusedFingerprint == fingerprint,
                    isOnCurrentSpace: cgWindow != nil || isMinimized,
                    axApplication: axApplication,
                    axWindow: window
                )
            }
        }

        return WindowSwitcherStackOrdering.sorted(
            indexedItems,
            visibleStackRankByWindowID: stackRankByWindowID
        )
    }
    nonisolated func enrichWindows(from fastItems: [WindowSwitcherItem]) async -> [WindowSwitcherItem] {
        let startedAt = ContinuousClock.now
        await Task.yield()
        let enrichedItems = indexWindows()
        let elapsed = startedAt.duration(to: .now)
        let mergedItems = WindowSwitcherEnrichmentMerger.merge(
            enrichedItems: enrichedItems,
            into: fastItems
        )
        DisplayPilotLog.performance.info(
            "AX-enriched \(mergedItems.count, privacy: .public) switcher items in \(String(describing: elapsed), privacy: .public)"
        )
        return mergedItems
    }

    nonisolated func indexWindowsOffMain() async -> [WindowSwitcherItem] {
        await Task.detached(priority: .utility) { [self] in
            indexWindows()
        }.value
    }

    nonisolated func enrichWindowsOffMain(from fastItems: [WindowSwitcherItem]) async -> [WindowSwitcherItem] {
        let enrichedItems = await indexWindowsOffMain()
        return WindowSwitcherEnrichmentMerger.merge(
            enrichedItems: enrichedItems,
            into: fastItems
        )
    }

    nonisolated private func shouldIndex(_ application: NSRunningApplication) -> Bool {
        guard application.processIdentifier != currentProcessID,
              application.activationPolicy == .regular || application.activationPolicy == .accessory
        else {
            return false
        }

        return true
    }

    nonisolated private func copyWindows(from appElement: AXUIElement) -> [AXUIElement] {
        guard permissionChecker.isAccessibilityTrusted(prompt: false) else {
            return []
        }

        var value: CFTypeRef?
        let result = AXUIElementCopyAttributeValue(appElement, kAXWindowsAttribute as CFString, &value)
        guard result == .success, let windows = value as? [AXUIElement] else {
            return []
        }

        return windows
    }

    nonisolated private func focusedWindowFingerprint(frontmostPID: pid_t?) -> WindowSwitcherWindowFingerprint? {
        guard permissionChecker.isAccessibilityTrusted(prompt: false), let frontmostPID else {
            return nil
        }

        let appElement = AXUIElementCreateApplication(frontmostPID)
        AXUIElementSetMessagingTimeout(appElement, Self.messagingTimeout)
        var value: CFTypeRef?
        let result = AXUIElementCopyAttributeValue(appElement, kAXFocusedWindowAttribute as CFString, &value)
        guard result == .success,
              let window = AXTypeSafety.element(from: value)
        else {
            return nil
        }
        AXUIElementSetMessagingTimeout(window, Self.messagingTimeout)

        return WindowSwitcherWindowFingerprint(
            processIdentifier: frontmostPID,
            title: AXWindowHelpers.copyString(window, attribute: kAXTitleAttribute) ?? "",
            frame: AXWindowHelpers.frame(of: window)
        )
    }

    nonisolated private func matchCGWindow(
        title: String,
        frame: CGRect?,
        processIdentifier: pid_t,
        in windows: [CGWindowInfo]
    ) -> CGWindowInfo? {
        let candidates = windows.filter { $0.processIdentifier == processIdentifier }
        if let frame {
            return candidates.first { candidate in
                candidate.title == title && candidate.frame.displayPilotApproxEquals(frame)
            } ?? candidates.first { $0.frame.displayPilotApproxEquals(frame) }
        }

        return candidates.first { $0.title == title }
    }
}
