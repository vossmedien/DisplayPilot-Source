import Foundation

struct WindowSwitcherActionHint: Equatable, Sendable {
    let systemImage: String
    let title: String
    let detail: String
    let shortcut: String?

    init(
        systemImage: String,
        title: String,
        detail: String,
        shortcut: String? = nil
    ) {
        self.systemImage = systemImage
        self.title = title
        self.detail = detail
        self.shortcut = shortcut
    }

    static var moreLayouts: WindowSwitcherActionHint {
        WindowSwitcherActionHint(
            systemImage: "rectangle.grid.2x2",
            title: L10n.string("windowSwitcher.action.moreLayouts", "Weitere Layouts"),
            detail: L10n.string(
                "windowSwitcher.action.moreLayouts.help",
                "Weitere Fensterpositionen und Layout-Aktionen."
            )
        )
    }

    static var exclusions: WindowSwitcherActionHint {
        WindowSwitcherActionHint(
            systemImage: "eye.slash",
            title: L10n.string("windowSwitcher.exclusion.menu", "Ausschlussaktionen"),
            detail: L10n.string(
                "windowSwitcher.exclusion.menu.help",
                "App oder Fenster aus dem Fensterwechsler ausblenden."
            )
        )
    }
}

extension WindowSwitcherAction {
    var hint: WindowSwitcherActionHint {
        WindowSwitcherActionHint(
            systemImage: systemImage,
            title: title,
            detail: help,
            shortcut: keyboardShortcutDisplayTitle
        )
    }
}
