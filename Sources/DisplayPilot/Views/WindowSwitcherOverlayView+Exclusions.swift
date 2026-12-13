import SwiftUI

extension WindowSwitcherOverlayView {
    @ViewBuilder
    func exclusionContextMenu(for item: WindowSwitcherPresentationItem) -> some View {
        if WindowSwitcherExclusionSettings.normalizedBundleIdentifier(item.bundleIdentifier) != nil {
            Button {
                store.excludeApplication(withItemID: item.id)
            } label: {
                Label(
                    L10n.string(
                        "windowSwitcher.exclusion.hideApp",
                        "App im Fensterwechsler ausblenden"
                    ),
                    systemImage: "app.badge"
                )
            }
            .accessibilityLabel(L10n.format(
                "windowSwitcher.exclusion.hideNamedApp.accessibility",
                "%@ im Fensterwechsler ausblenden",
                item.appName
            ))
        }

        Button {
            store.excludeWindowForSession(withItemID: item.id)
        } label: {
            Label(
                L10n.string(
                    "windowSwitcher.exclusion.hideSessionWindow",
                    "Für diese Sitzung ausblenden"
                ),
                systemImage: "rectangle.badge.minus"
            )
        }
        .accessibilityLabel(L10n.format(
            "windowSwitcher.exclusion.hideNamedWindow.accessibility",
            "%@ für diese Sitzung ausblenden",
            item.displayTitle
        ))
    }

    @ViewBuilder
    func exclusionActionMenu(item: WindowSwitcherPresentationItem) -> some View {
        Menu {
            exclusionContextMenu(for: item)
        } label: {
            Image(systemName: "eye.slash")
                .frame(width: 28, height: 24)
        }
        .menuStyle(.borderlessButton)
        .accessibilityLabel(L10n.string(
            "windowSwitcher.exclusion.menu",
            "Ausschlussaktionen"
        ))
        .accessibilityHint(L10n.string(
            "windowSwitcher.exclusion.menu.help",
            "App oder Fenster aus dem Fensterwechsler ausblenden."
        ))
        .onHover { updateActionHint($0 ? .exclusions : nil) }
    }

    @ViewBuilder
    var exclusionNotice: some View {
        if let message = state.exclusionNoticeMessage {
            HStack(spacing: 8) {
                Image(systemName: "eye.slash")
                    .accessibilityHidden(true)
                Text(message)
                    .font(.caption)
                    .lineLimit(2)
                Spacer(minLength: 8)
                Button(L10n.string("windowSwitcher.exclusion.undo", "Rückgängig")) {
                    store.undoLastExclusion()
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .help(L10n.string(
                    "windowSwitcher.exclusion.undo.help",
                    "Den zuletzt vorgenommenen Ausschluss zurücknehmen."
                ))
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 7)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 10))
            .accessibilityElement(children: .contain)
        }
    }
}
