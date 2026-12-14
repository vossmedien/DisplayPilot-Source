import AppKit

@MainActor
extension WindowTabStripContentView {
    @objc func selectPrevious() {
        guard let groupID = presentation?.groupID else { return }
        actions.previous(groupID)
    }

    @objc func selectNext() {
        guard let groupID = presentation?.groupID else { return }
        actions.next(groupID)
    }

    @objc func showOptions(_ sender: NSButton) {
        let menu = makeGroupMenu()
        menu.popUp(
            positioning: nil,
            at: CGPoint(x: sender.bounds.minX, y: sender.bounds.minY - 2),
            in: sender
        )
    }

    @objc func expandCompactHandle() {
        onExpandCompactHandle()
    }

    @objc func dissolveGroup() {
        guard let groupID = presentation?.groupID else { return }
        actions.dissolve(groupID)
    }

    @objc func openSettings() {
        actions.openSettings()
    }

    func makeGroupMenu() -> NSMenu {
        let menu = NSMenu()
        menu.addItem(menuItem(
            title: L10n.string("windows.tabGroups.previous", "Vorheriger Tab"),
            symbol: "chevron.left",
            action: #selector(selectPrevious)
        ))
        menu.addItem(menuItem(
            title: L10n.string("windows.tabGroups.next", "Nächster Tab"),
            symbol: "chevron.right",
            action: #selector(selectNext)
        ))
        menu.addItem(.separator())
        menu.addItem(menuItem(
            title: L10n.string("windows.tabGroups.dissolve", "Fenstergruppe auflösen"),
            symbol: "rectangle.stack.badge.minus",
            action: #selector(dissolveGroup)
        ))
        menu.addItem(.separator())
        menu.addItem(menuItem(
            title: L10n.string("windows.tabGroups.settings", "Fenster-Tabs konfigurieren …"),
            symbol: "gearshape",
            action: #selector(openSettings)
        ))
        return menu
    }

    func menuItem(title: String, symbol: String, action: Selector) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.target = self
        item.image = NSImage(systemSymbolName: symbol, accessibilityDescription: title)
        return item
    }
}

