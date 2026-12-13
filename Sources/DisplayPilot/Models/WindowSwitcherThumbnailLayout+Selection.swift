import Foundation

extension WindowSwitcherThumbnailSize {
    func layout(itemCount: Int) -> WindowSwitcherThumbnailLayout {
        switch self {
        case .automatic:
            return automaticLayout(itemCount: itemCount)
        case .compact:
            return WindowSwitcherThumbnailLayout.compact.withColumnCount(
                min(max(itemCount, 1), 5)
            )
        case .regular:
            return WindowSwitcherThumbnailLayout.regular.withColumnCount(
                min(max(itemCount, 1), 4)
            )
        case .large:
            return WindowSwitcherThumbnailLayout.large.withColumnCount(
                min(max(itemCount, 1), 2)
            )
        }
    }

    private func automaticLayout(itemCount: Int) -> WindowSwitcherThumbnailLayout {
        if itemCount <= 2 {
            return WindowSwitcherThumbnailLayout.large.withColumnCount(max(itemCount, 1))
        }
        if itemCount >= 11 {
            return WindowSwitcherThumbnailLayout.dense.withColumnCount(
                min(itemCount, WindowSwitcherThumbnailLayout.maximumColumnCount)
            )
        }
        if itemCount >= 8 {
            return WindowSwitcherThumbnailLayout.compact.withColumnCount(min(itemCount, 5))
        }
        return WindowSwitcherThumbnailLayout.regular.withColumnCount(min(itemCount, 4))
    }
}
