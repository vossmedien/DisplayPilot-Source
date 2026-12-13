import SwiftUI

extension WindowSwitcherOverlayView {
    func scrollToSelectedItem(with proxy: ScrollViewProxy) {
        guard state.items.indices.contains(state.selectedIndex) else {
            return
        }

        let id = state.items[state.selectedIndex].id
        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.12)) {
            proxy.scrollTo(id, anchor: .center)
        }
    }

    @ViewBuilder
    func selectedWindowActionBar(for index: Int) -> some View {
        if showsRowActionBar, index == state.selectedIndex {
            actionBar
                .transition(.opacity.combined(with: .move(edge: .top)))
        }
    }

    func selectAndCommit(_ item: WindowSwitcherPresentationItem) {
        store.selectItem(withID: item.id)
        store.commitSelection()
    }

    func selectOnHover(_ item: WindowSwitcherPresentationItem, isInside: Bool) {
        if !isInside {
            if hoveredItemID == item.id {
                hoveredItemID = nil
            }
            return
        }

        hoveredItemID = item.id
        guard hoverSelectionGate.isArmed, state.selectedItem?.id != item.id else {
            return
        }

        store.selectItem(withID: item.id)
    }
}
