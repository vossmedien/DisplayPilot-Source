import Foundation

struct WindowSwitcherScopeBadge: Equatable, Identifiable, Sendable {
    let id: String
    let title: String
    let systemImage: String
}

enum WindowSwitcherScopeBadgeBuilder {
    static func badges(
        settings: WindowSwitcherSettings,
        shortcutScope: WindowSwitcherShortcutScope
    ) -> [WindowSwitcherScopeBadge] {
        var result: [WindowSwitcherScopeBadge] = []

        switch shortcutScope {
        case .currentApp:
            result.append(badge("app", shortcutScope.title, "app"))
        case .currentWorkspace:
            result.append(badge("workspace", shortcutScope.title, "square.grid.2x2"))
        case .currentDisplay, .allWindows:
            break
        }

        if shortcutScope == .currentDisplay {
            result.append(badge("display", shortcutScope.title, "display"))
        } else {
            switch settings.screenScope {
            case .allDisplays:
                result.append(badge("display", settings.screenScope.title, "rectangle.on.rectangle"))
            case .cursorDisplay, .focusedDisplay:
                result.append(badge("display", settings.screenScope.title, "display"))
            }
        }

        result.append(badge("space", settings.spaceScope.title, "square.stack.3d.up"))
        return result
    }

    private static func badge(
        _ id: String,
        _ title: String,
        _ systemImage: String
    ) -> WindowSwitcherScopeBadge {
        WindowSwitcherScopeBadge(id: id, title: title, systemImage: systemImage)
    }
}
