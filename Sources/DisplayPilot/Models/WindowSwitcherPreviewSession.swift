import Foundation

struct WindowSwitcherPreviewSession {
    let items: [WindowSwitcherItem]
    let selectedItemID: String?
    let captureLimit: Int

    var capturedItems: [WindowSwitcherItem] {
        let visibleItems = Array(items.prefix(captureLimit))
        guard let selectedItem = selectedItem else {
            return visibleItems
        }

        var result = [selectedItem]
        result.append(contentsOf: visibleItems.filter { $0.id != selectedItem.id })
        return Array(result.prefix(captureLimit))
    }

    var fallbackItems: [WindowSwitcherItem] {
        let capturedItemIDs = Set(capturedItems.map(\.id))
        return items.filter { !capturedItemIDs.contains($0.id) }
    }

    private var selectedItem: WindowSwitcherItem? {
        guard let selectedItemID else {
            return nil
        }

        return items.first { $0.id == selectedItemID }
    }
}
