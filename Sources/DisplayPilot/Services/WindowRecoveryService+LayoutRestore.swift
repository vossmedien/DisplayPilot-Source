import AppKit
import ApplicationServices
import Foundation

extension WindowRecoveryService {
    func restoreLayout(_ snapshot: WindowLayoutSnapshot) throws -> WindowLayoutRestoreResult {
        try restoreLayout(snapshot, onlyItemIDs: nil)
    }

    func restoreLayout(
        _ snapshot: WindowLayoutSnapshot,
        onlyItemIDs: Set<String>?
    ) throws -> WindowLayoutRestoreResult {
        guard isAccessibilityTrusted(prompt: true) else {
            throw WindowRecoveryError.accessibilityPermissionRequired
        }

        var windowsByBundleID = windowCandidatesByBundleIdentifier()
        let appFallbackItemsByBundleID = WindowLayoutRestorePlanner
            .appFallbackItemsByBundleIdentifier(for: snapshot.windows)
        var restored = 0
        var skipped = 0
        var minimized = 0
        var movedBetweenSpaces = 0
        var unresolvedSpaces = 0
        var appsWithoutDisplay: [String] = []
        var restoredItemIDs: [String] = []
        var minimizedItemIDs: [String] = []
        var skippedItemIDs: [String] = []
        // Items that still have no live window, in layout order. A follow-up
        // pass may only move windows that belong to one of these items.
        var pendingItemIDs: [String] = []
        var bundleByItemID: [String: String] = [:]

        for item in snapshot.windows {
            if let onlyItemIDs, !onlyItemIDs.contains(item.id) {
                continue
            }
            bundleByItemID[item.id] = item.appBundleIdentifier
            guard var windows = windowsByBundleID[item.appBundleIdentifier], !windows.isEmpty else {
                pendingItemIDs.append(item.id)
                continue
            }
            guard let matchIndex = matchingWindowCandidateIndex(for: item, in: windows) else {
                pendingItemIDs.append(item.id)
                continue
            }

            let candidate = windows.remove(at: matchIndex)
            windowsByBundleID[item.appBundleIdentifier] = windows
            if candidate.isMinimized {
                // A minimized window has no visible geometry to correct. It is
                // reported instead of silently resized or unminimized.
                minimized += 1
                minimizedItemIDs.append(item.id)
                continue
            }
            guard let targetScreen = targetScreen(for: item) else {
                skipped += 1
                skippedItemIDs.append(item.id)
                let appName = item.appName ?? item.appBundleIdentifier
                if item.displayID != nil, !appsWithoutDisplay.contains(appName) {
                    appsWithoutDisplay.append(appName)
                }
                continue
            }

            recordSpaceRestore(
                restoreSpace(for: item, window: candidate.window),
                movedBetweenSpaces: &movedBetweenSpaces,
                unresolvedSpaces: &unresolvedSpaces
            )
            let targetFrame = Self.denormalizedFrame(
                item.normalizedFrame,
                in: targetScreen.visibleFrame
            )
            if applyRestoredFrame(targetFrame, to: candidate.window) {
                restored += 1
                restoredItemIDs.append(item.id)
            } else {
                skipped += 1
                skippedItemIDs.append(item.id)
            }
        }

        for (bundleIdentifier, fallbackItem) in appFallbackItemsByBundleID {
            guard var windows = windowsByBundleID[bundleIdentifier], !windows.isEmpty else {
                continue
            }
            // Only windows of items that are still outstanding may be moved, and
            // each item is satisfied at most once. Moving every leftover window
            // moved the same saved window again in each follow-up pass.
            var pendingForBundle = pendingItemIDs.filter {
                bundleByItemID[$0] == bundleIdentifier
            }
            guard !pendingForBundle.isEmpty else { continue }

            let placeableWindows = windows.filter { !$0.isMinimized }
            let minimizedCount = windows.count - placeableWindows.count
            windows = placeableWindows
            windowsByBundleID[bundleIdentifier] = windows
            guard !windows.isEmpty else {
                minimized += minimizedCount
                continue
            }
            guard let targetScreen = targetScreen(for: fallbackItem) else {
                skipped += min(windows.count, pendingForBundle.count)
                continue
            }

            let targetFrame = Self.denormalizedFrame(
                fallbackItem.normalizedFrame,
                in: targetScreen.visibleFrame
            )
            for candidate in windows {
                guard !pendingForBundle.isEmpty else { break }
                recordSpaceRestore(
                    restoreSpace(for: fallbackItem, window: candidate.window),
                    movedBetweenSpaces: &movedBetweenSpaces,
                    unresolvedSpaces: &unresolvedSpaces
                )
                if applyRestoredFrame(targetFrame, to: candidate.window) {
                    restored += 1
                    restoredItemIDs.append(pendingForBundle.removeFirst())
                } else {
                    skipped += 1
                    skippedItemIDs.append(pendingForBundle.removeFirst())
                }
            }
            windows.removeAll()
            windowsByBundleID[bundleIdentifier] = windows
        }

        // An item is only outstanding when neither the main pass nor the
        // fallback pass could give it a window.
        let satisfiedIDs = Set(restoredItemIDs)
            .union(minimizedItemIDs)
            .union(skippedItemIDs)
        let missingItemIDs = pendingItemIDs.filter { !satisfiedIDs.contains($0) }

        return WindowLayoutRestoreResult(
            restoredWindows: restored,
            missingWindows: missingItemIDs.count,
            skippedWindows: skipped,
            movedBetweenSpaces: movedBetweenSpaces,
            unresolvedSpaces: unresolvedSpaces,
            appsWithoutDisplay: appsWithoutDisplay,
            missingItemIDs: missingItemIDs,
            minimizedWindows: minimized,
            restoredItemIDs: restoredItemIDs,
            minimizedItemIDs: minimizedItemIDs,
            skippedItemIDs: skippedItemIDs
        )
    }

    private func restoreSpace(
        for item: WindowLayoutItem,
        window: AXUIElement
    ) -> WindowSpaceRestoreOutcome? {
        guard let reference = item.spaceReference else {
            return nil
        }
        guard !reference.isOnAllSpaces else {
            return .unchanged
        }
        guard windowSpaceController.isAvailable else {
            return .unsupported
        }
        guard let windowID = windowSpaceController.windowID(for: window) else {
            return .failed
        }
        return windowSpaceController.restore(windowID: windowID, to: reference)
    }

    private func recordSpaceRestore(
        _ outcome: WindowSpaceRestoreOutcome?,
        movedBetweenSpaces: inout Int,
        unresolvedSpaces: inout Int
    ) {
        guard let outcome else {
            return
        }
        if outcome.movedWindow {
            movedBetweenSpaces += 1
        } else if outcome.unresolved {
            unresolvedSpaces += 1
        }
    }

    private func applyRestoredFrame(_ frame: CGRect, to window: AXUIElement) -> Bool {
        apply(frame: frame, to: window)
    }
}
