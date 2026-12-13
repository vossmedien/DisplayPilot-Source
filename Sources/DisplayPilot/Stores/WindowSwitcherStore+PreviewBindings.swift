import Foundation

extension WindowSwitcherStore {
    func invalidatePreviewBindings(
        changingFrom previousItems: [WindowSwitcherItem],
        to nextItems: [WindowSwitcherItem],
        authoritative: Bool = true
    ) {
        let previousKeys = Dictionary(
            previousItems.map {
                ($0.id, WindowSwitcherPreviewCacheKey(item: $0))
            },
            uniquingKeysWith: { _, latest in latest }
        )
        let nextIDs = Set(nextItems.map(\.id))
        let previousIdentityKeys = Set(
            previousItems.compactMap(WindowSwitcherPreviewCacheKey.init(item:))
        )
        let nextIdentityKeys = Set(
            nextItems.compactMap(WindowSwitcherPreviewCacheKey.init(item:))
        )
        if previousIdentityKeys != nextIdentityKeys {
            cancelActivePreviewCapture()
        }

        for item in nextItems
        where previousKeys[item.id] != WindowSwitcherPreviewCacheKey(item: item) {
            previewsByItemID.removeValue(forKey: item.id)
            previewCellsByItemID[item.id]?.update(preview: nil, state: .pending)
        }

        for itemID in Set(previousItems.map(\.id)).subtracting(nextIDs) {
            previewRetryAttemptsByItemID.removeValue(forKey: itemID)
            previewsByItemID.removeValue(forKey: itemID)
            previewCellsByItemID.removeValue(forKey: itemID)
        }
        for itemID in Set(previewsByItemID.keys).subtracting(nextIDs) {
            previewsByItemID.removeValue(forKey: itemID)
            previewCellsByItemID.removeValue(forKey: itemID)
        }
        if authoritative { previewCache.retainOnly(nextIdentityKeys) }
        prunePreviewCache()
    }

    func retainFrozenPreviewBindings(matching refreshedItems: [WindowSwitcherItem]) {
        let refreshedKeysByItemID = Dictionary(
            refreshedItems.compactMap { item in
                WindowSwitcherPreviewCacheKey(item: item).map { (item.id, $0) }
            },
            uniquingKeysWith: { _, latest in latest }
        )
        let invalidBindings = items.compactMap { item -> (String, WindowSwitcherPreviewCacheKey)? in
            guard let currentKey = WindowSwitcherPreviewCacheKey(item: item),
                  let refreshedKey = refreshedKeysByItemID[item.id],
                  currentKey != refreshedKey
            else { return nil }
            return (item.id, currentKey)
        }
        if !invalidBindings.isEmpty { cancelActivePreviewCapture() }
        for (itemID, key) in invalidBindings {
            previewCache.remove(key)
            previewsByItemID.removeValue(forKey: itemID)
            previewCellsByItemID[itemID]?.update(preview: nil, state: .pending)
        }
        prunePreviewCache()
    }

    func prunePreviewCache(now: Date = Date()) {
        previewCache.pruneExpired(now: now)
    }
}
