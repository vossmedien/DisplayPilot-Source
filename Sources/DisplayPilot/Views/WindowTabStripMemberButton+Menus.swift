import AppKit

@MainActor
extension WindowTabStripMemberButton {
    func makeMenu() -> NSMenu {
        let menu = NSMenu()
        let activate = menuItem(
            title: L10n.string("windows.tabGroups.activate", "Tab aktivieren"),
            symbol: "rectangle.on.rectangle",
            action: #selector(activateMember)
        )
        activate.isEnabled = member.isAvailable
        menu.addItem(activate)
        let close = menuItem(
            title: L10n.string("windows.tabGroups.close", "Fenster schließen"),
            symbol: "xmark",
            action: #selector(closeMember)
        )
        close.isEnabled = member.isAvailable
        menu.addItem(close)
        menu.addItem(.separator())
        menu.addItem(menuItem(
            title: L10n.string("windows.tabGroups.detach", "Aus Fenstergruppe lösen"),
            symbol: "rectangle.badge.minus",
            action: #selector(detachMember)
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

