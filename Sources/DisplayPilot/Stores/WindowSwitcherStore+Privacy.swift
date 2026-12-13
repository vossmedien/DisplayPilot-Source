import Foundation

extension WindowSwitcherStore {
    func privacyDecision(for item: WindowSwitcherItem) -> PrivacyGuardDecision {
        PrivacyGuardPolicy(settings: privacyGuardSettings).decision(
            for: PrivacyWindowDescriptor(
                bundleIdentifier: item.bundleIdentifier,
                windowTitle: item.windowTitle
            )
        )
    }

    func purgeProtectedPreviews() {
        cancelActivePreviewCapture()

        for item in items where privacyDecision(for: item).protectionMode != nil {
            previewsByItemID.removeValue(forKey: item.id)
            previewCellsByItemID[item.id]?.update(
                preview: nil,
                state: .unavailable(Self.protectedPreviewReason)
            )
            if let key = WindowSwitcherPreviewCacheKey(item: item) {
                previewCache.remove(key)
            }
        }
    }

    static let protectedPreviewReason = WindowSwitcherPreviewFallbackReason.privacyProtected
}
