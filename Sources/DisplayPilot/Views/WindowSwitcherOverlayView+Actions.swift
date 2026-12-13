import SwiftUI

extension WindowSwitcherOverlayView {
    @ViewBuilder
    var actionBar: some View {
        if let item = state.selectedItem, !state.settings.enabledActions.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    focusButton
                    actionButton(.close, item: item)
                    actionButton(.minimizeOrRestore, item: item)
                    actionButton(.toggleFullscreen, item: item)
                    actionButton(.moveToCurrentDisplay, item: item)

                    if state.settings.hasEnabledAction(in: layoutActions + secondaryLayoutActions) {
                        Spacer(minLength: 6)
                    }

                    ForEach(layoutActions) { action in
                        actionButton(action, item: item)
                    }

                    layoutMenu(item: item)
                    exclusionActionMenu(item: item)
                }

                if showsFooterActionBar {
                    Divider()
                        .opacity(0.45)
                    footer
                        .padding(.horizontal, 2)
                }
            }
            .padding(8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(alignment: .top) {
                if let hoveredActionHint {
                    WindowSwitcherActionTooltip(hint: hoveredActionHint)
                        .frame(maxWidth: 360, alignment: .leading)
                        .alignmentGuide(.top) { dimensions in
                            dimensions[.bottom] + 8
                        }
                        .transition(.opacity.combined(with: .move(edge: .bottom)))
                }
            }
            .zIndex(2)
            .onDisappear { hoveredActionHint = nil }
        }
    }

    @ViewBuilder
    private var focusButton: some View {
        if isActionAvailable(.focus) {
            WindowSwitcherActionButton(windowAction: .focus, onHover: updateActionHint) {
                store.commitSelection()
            }
        }
    }

    @ViewBuilder
    private func actionButton(_ action: WindowSwitcherAction, item: WindowSwitcherPresentationItem) -> some View {
        if isActionAvailable(action) {
            WindowSwitcherActionButton(windowAction: action, onHover: updateActionHint) {
                store.perform(action, onItemID: item.id)
            }
        }
    }

    @ViewBuilder
    private func layoutMenu(item: WindowSwitcherPresentationItem) -> some View {
        let visibleActions = secondaryLayoutActions.filter(isActionAvailable)
        if !visibleActions.isEmpty ||
            (state.allowsWindowManagementActions && !state.customSnapPresets.isEmpty) {
            Menu {
                layoutMenuSection(
                    L10n.string("windowSwitcher.action.menu.halves", "Hälften"),
                    actions: halfLayoutActions,
                    item: item
                )
                layoutMenuSection(
                    L10n.string("windowSwitcher.action.menu.quarters", "Viertel"),
                    actions: quarterLayoutActions,
                    item: item
                )
                layoutMenuSection(
                    L10n.string("windowSwitcher.action.menu.thirds", "Drittel"),
                    actions: thirdLayoutActions,
                    item: item
                )
                gridPresetMenuSection(item: item)
                customPresetMenuSection(item: item)
                layoutMenuSection(
                    L10n.string("windowSwitcher.action.menu.more", "Weitere Aktionen"),
                    actions: utilityLayoutActions,
                    item: item
                )
            } label: {
                WindowSwitcherLayoutMenuLabel(onHover: updateActionHint)
            }
            .menuStyle(.borderlessButton)
            .accessibilityLabel(L10n.string("windowSwitcher.action.moreLayouts", "Weitere Layouts"))
            .accessibilityHint(L10n.string("windowSwitcher.action.moreLayouts.help", "Weitere Fensterpositionen und Layout-Aktionen."))
        }
    }

    @ViewBuilder
    private func gridPresetMenuSection(item: WindowSwitcherPresentationItem) -> some View {
        if state.allowsWindowManagementActions {
            Section(L10n.string("windowSwitcher.action.menu.grid", "Raster")) {
                ForEach(WindowSnapGridPreset.defaultThreeByThree) { gridPreset in
                    Button {
                        store.performCustomSnapPreset(gridPreset.preset, onItemID: item.id)
                    } label: {
                        Label(gridPreset.title, systemImage: "square.grid.3x3")
                    }
                    .help(gridPreset.accessibilityTitle)
                }
            }

            Section(L10n.string("windowSwitcher.action.menu.gridAreas", "Raster-Bereiche")) {
                ForEach(WindowSnapGridPreset.defaultThreeByThreeAreas) { gridPreset in
                    Button {
                        store.performCustomSnapPreset(gridPreset.preset, onItemID: item.id)
                    } label: {
                        Label(gridPreset.title, systemImage: "square.grid.3x3")
                    }
                    .help(gridPreset.accessibilityTitle)
                }
            }
        }
    }

    @ViewBuilder
    private func customPresetMenuSection(item: WindowSwitcherPresentationItem) -> some View {
        if state.allowsWindowManagementActions, !state.customSnapPresets.isEmpty {
            Section(L10n.string("windowSwitcher.action.menu.custom", "Eigene Positionen")) {
                ForEach(state.customSnapPresets) { preset in
                    Button {
                        store.performCustomSnapPreset(preset, onItemID: item.id)
                    } label: {
                        Label(preset.displayName, systemImage: "rectangle.dashed")
                    }
                    .help(L10n.format("windows.customSnap.apply.named.help", "%@ auf fokussiertes Fenster anwenden.", preset.displayName))
                }
            }
        }
    }

    @ViewBuilder
    private func layoutMenuSection(
        _ title: String,
        actions: [WindowSwitcherAction],
        item: WindowSwitcherPresentationItem
    ) -> some View {
        let visibleActions = actions.filter(isActionAvailable)
        if !visibleActions.isEmpty {
            Section(title) {
                ForEach(visibleActions) { action in
                    layoutMenuButton(action, item: item)
                }
            }
        }
    }

    private func layoutMenuButton(_ action: WindowSwitcherAction, item: WindowSwitcherPresentationItem) -> some View {
        Button {
            store.perform(action, onItemID: item.id)
        } label: {
            Label(action.menuTitle, systemImage: action.systemImage)
        }
        .help(action.helpWithShortcut)
    }

}

private struct WindowSwitcherLayoutMenuLabel: View {
    let onHover: (WindowSwitcherActionHint?) -> Void

    var body: some View {
        Image(systemName: "rectangle.grid.2x2")
            .frame(width: 28, height: 24)
            .onHover { onHover($0 ? .moreLayouts : nil) }
    }
}
