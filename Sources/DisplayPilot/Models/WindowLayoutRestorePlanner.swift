import Foundation

enum WindowLayoutRestorePlanner {
    static func appFallbackItemsByBundleIdentifier(
        for items: [WindowLayoutItem]
    ) -> [String: WindowLayoutItem] {
        let groupedItems = Dictionary(grouping: items, by: \.appBundleIdentifier)
        return groupedItems.compactMapValues { bundleItems in
            bundleItems.count == 1 ? bundleItems[0] : nil
        }
    }
}
