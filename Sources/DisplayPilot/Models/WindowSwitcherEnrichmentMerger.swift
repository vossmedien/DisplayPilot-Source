import CoreGraphics
import Foundation

enum WindowSwitcherEnrichmentMerger {
    static func merge(
        enrichedItems: [WindowSwitcherItem],
        into fastItems: [WindowSwitcherItem]
    ) -> [WindowSwitcherItem] {
        guard !fastItems.isEmpty else {
            return enrichedItems
        }

        var unmatchedEnrichedItems = enrichedItems
        let mergedFastItems = fastItems.map { fastItem in
            guard let index = unmatchedEnrichedItems.firstIndex(where: {
                matches($0, fastItem: fastItem)
            }) else {
                return fastItem
            }
            return unmatchedEnrichedItems.remove(at: index)
        }

        return deduplicatingItems(mergedFastItems + unmatchedEnrichedItems)
    }

    static func appendingItemsMissingFromFastIndex(
        _ cachedItems: [WindowSwitcherItem],
        to fastItems: [WindowSwitcherItem]
    ) -> [WindowSwitcherItem] {
        var unmatchedCachedItems = cachedItems
        for fastItem in fastItems {
            if let index = unmatchedCachedItems.firstIndex(where: {
                matches($0, fastItem: fastItem)
            }) {
                unmatchedCachedItems.remove(at: index)
            }
        }

        return deduplicatingItems(fastItems + unmatchedCachedItems)
    }

    static func reusingCachedEnrichment(
        _ cachedItems: [WindowSwitcherItem],
        in fastItems: [WindowSwitcherItem]
    ) -> [WindowSwitcherItem] {
        var unmatchedCachedItems = cachedItems
        let mergedItems = fastItems.map { fastItem in
            guard let index = unmatchedCachedItems.firstIndex(where: {
                matches($0, fastItem: fastItem)
            }) else {
                return fastItem
            }

            let cachedItem = unmatchedCachedItems.remove(at: index)
            return WindowSwitcherItem(
                id: fastItem.id,
                processIdentifier: fastItem.processIdentifier,
                bundleIdentifier: fastItem.bundleIdentifier,
                processGeneration: fastItem.processGeneration,
                appName: fastItem.appName,
                windowTitle: fastItem.windowTitle,
                captureTitleFingerprint: fastItem.captureTitleFingerprint,
                windowID: fastItem.windowID,
                displayID: fastItem.displayID,
                frame: fastItem.frame,
                isMinimized: fastItem.isMinimized,
                isHidden: fastItem.isHidden,
                isFullscreen: cachedItem.isFullscreen,
                isWindowlessApp: fastItem.isWindowlessApp,
                isFocusedWindow: fastItem.isFocusedWindow,
                isOnCurrentSpace: fastItem.isOnCurrentSpace,
                spaceDescription: cachedItem.spaceDescription,
                axApplication: fastItem.axApplication ?? cachedItem.axApplication,
                axWindow: fastItem.axWindow ?? cachedItem.axWindow,
                previewState: fastItem.previewState
            )
        }

        return deduplicatingItems(mergedItems + unmatchedCachedItems)
    }

    private static func matches(_ enrichedItem: WindowSwitcherItem, fastItem: WindowSwitcherItem) -> Bool {
        guard enrichedItem.processIdentifier == fastItem.processIdentifier,
              enrichedItem.bundleIdentifier?.lowercased() == fastItem.bundleIdentifier?.lowercased(),
              enrichedItem.processGeneration == fastItem.processGeneration
        else { return false }

        if enrichedItem.id == fastItem.id {
            return true
        }

        if let enrichedWindowID = enrichedItem.windowID,
           let fastWindowID = fastItem.windowID,
           enrichedWindowID == fastWindowID {
            return true
        }

        return enrichedItem.windowTitle == fastItem.windowTitle &&
            framesMatch(enrichedItem.frame, fastItem.frame)
    }

    private static func framesMatch(_ lhs: CGRect?, _ rhs: CGRect?) -> Bool {
        guard let lhs, let rhs else {
            return false
        }

        return lhs.displayPilotApproxEquals(rhs)
    }

    static func deduplicatingItems(
        _ items: [WindowSwitcherItem]
    ) -> [WindowSwitcherItem] {
        var seenItemIDs = Set<String>()
        return items.filter { seenItemIDs.insert($0.id).inserted }
    }
}
