import AppKit
import SwiftUI

struct WindowSwitcherOverlayView: View {
    let store: WindowSwitcherStore
    @ObservedObject var presentationStore: WindowSwitcherPresentationStore
    @State var hoveredActionHint: WindowSwitcherActionHint?
    @State var hoveredItemID: String?
    @State var hoverSelectionGate = WindowSwitcherHoverSelectionGate()
    @Environment(\.accessibilityReduceMotion) var reduceMotion

    init(store: WindowSwitcherStore) {
        self.store = store
        presentationStore = store.presentationStore
    }

    var body: some View {
        let isCompact = state.settings.appearanceStyle == .compactWindows

        GeometryReader { geometry in
            let panelLayout = WindowSwitcherPanelLayout(
                settings: state.settings,
                itemCount: state.layoutItemCount,
                thumbnailItemFrames: state.items.map(\.layoutFrame),
                hasSearchQuery: !state.searchQuery.isEmpty
            )
            let resolvedThumbnailLayout = panelLayout.resolvedThumbnailLayout(
                availableOverlayWidth: geometry.size.width
            )
            let cardWidth = state.settings.appearanceStyle == .thumbnails
                ? geometry.size.width
                : min(overlayWidth, geometry.size.width)

            overlayCard(
                isCompact: isCompact,
                maximumContentHeight: max(80, geometry.size.height - panelLayout.chromeHeight),
                thumbnailLayout: resolvedThumbnailLayout,
                cardWidth: cardWidth
            )
                .frame(width: cardWidth, alignment: .topLeading)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
        }
        .displayPilotAnimation(.easeOut(duration: 0.12), value: hoveredActionHint)
        .onAppear {
            hoverSelectionGate.reset(at: NSEvent.mouseLocation)
            hoveredItemID = nil
            WindowSwitcherPerformanceTracer.event("First paint")
        }
        .onContinuousHover { phase in
            switch phase {
            case .active:
                guard hoverSelectionGate.registerMovement(to: NSEvent.mouseLocation),
                      let hoveredItemID
                else { return }
                store.selectItem(withID: hoveredItemID)
            case .ended:
                hoveredItemID = nil
            }
        }
    }

    private func overlayCard(
        isCompact: Bool,
        maximumContentHeight: CGFloat,
        thumbnailLayout: WindowSwitcherThumbnailLayout,
        cardWidth: CGFloat
    ) -> some View {
        VStack(alignment: .leading, spacing: isCompact ? 6 : 12) {
            if isCompact {
                compactSearch
            } else {
                header
            }
            Group {
                if state.items.isEmpty {
                    emptyState(thumbnailLayout: thumbnailLayout)
                        .transition(.opacity)
                } else {
                    content(
                        maximumHeight: maximumContentHeight,
                        thumbnailLayout: thumbnailLayout
                    )
                    .transition(.opacity)
                }
            }
            .displayPilotAnimation(.easeOut(duration: 0.14), value: state.isLoading)

            exclusionNotice

            if !state.items.isEmpty, showsDetachedSelectedActionBar {
                actionBar
            }

            if !state.items.isEmpty, showsFooterActionBar {
                actionBar
            }

            if !isCompact, !showsFooterActionBar {
                footer
            }
        }
        .padding(isCompact ? 10 : 16)
        .frame(width: cardWidth)
        .displayPilotAccessibleSurface(cornerRadius: isCompact ? 16 : 22)
        .shadow(color: .black.opacity(0.28), radius: isCompact ? 18 : 28, x: 0, y: isCompact ? 10 : 18)
    }

    var state: WindowSwitcherPresentationState {
        presentationStore.state
    }
}
