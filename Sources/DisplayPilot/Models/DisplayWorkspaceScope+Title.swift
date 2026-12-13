import Foundation

extension DisplayWorkspaceScope {
    var title: String {
        switch self {
        case .builtInOnly:
            L10n.string("preset.builtInOnly.title", "Nur MacBook")
        case .builtInAndLG:
            "Mac + LG"
        case .builtInAndUltrawide:
            "Mac + 34"
        case .all:
            L10n.string("layout.allDisplays", "Alle Displays")
        }
    }
}
