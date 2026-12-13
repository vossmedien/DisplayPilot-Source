import AppKit

extension MenuBarControlStore {
    func icon(for item: MenuBarItemDescriptor) -> NSImage {
        if let cached = iconCache[item.id] {
            return cached
        }
        let image: NSImage
        if let applicationURL = item.applicationURL {
            image = NSWorkspace.shared.icon(forFile: applicationURL.path)
        } else {
            image = NSImage(systemSymbolName: "app", accessibilityDescription: nil) ?? NSImage()
        }
        image.size = NSSize(width: 18, height: 18)
        iconCache[item.id] = image
        return image
    }

    func removeStaleIcons() {
        let itemIDs = Set(items.map(\.id))
        iconCache = iconCache.filter { itemIDs.contains($0.key) }
    }
}
