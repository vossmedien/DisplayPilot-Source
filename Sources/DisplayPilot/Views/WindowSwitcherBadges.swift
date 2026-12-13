import SwiftUI

struct WindowSwitcherBadges: View {
    let item: WindowSwitcherPresentationItem

    var body: some View {
        HStack(spacing: 4) {
            if item.isMinimized {
                Image(systemName: "minus.rectangle")
                    .help(L10n.string("windowSwitcher.badge.minimized", "Minimiert"))
            }
            if item.isHidden {
                Image(systemName: "eye.slash")
                    .help(L10n.string("windowSwitcher.badge.hidden", "Ausgeblendet"))
            }
            if item.isFullscreen {
                Image(systemName: "arrow.up.left.and.arrow.down.right")
                    .help(L10n.string("windowSwitcher.badge.fullscreen", "Vollbild"))
            }
        }
    }
}
