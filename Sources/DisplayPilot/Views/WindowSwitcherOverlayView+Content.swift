import SwiftUI

extension WindowSwitcherOverlayView {
    @ViewBuilder
    func content(
        maximumHeight: CGFloat,
        thumbnailLayout: WindowSwitcherThumbnailLayout
    ) -> some View {
        if state.settings.appearanceStyle == .thumbnails {
            thumbnailContent(
                maximumHeight: maximumHeight,
                thumbnailLayout: thumbnailLayout
            )
        } else {
            ScrollViewReader { proxy in
                ScrollView {
                    contentBody
                }
                .scrollIndicators(.never)
                .frame(maxHeight: min(contentMaxHeight, maximumHeight), alignment: .top)
                .onAppear {
                    scrollToSelectedItem(with: proxy)
                }
                .onChange(of: state.selectedIndex) { _, _ in
                    scrollToSelectedItem(with: proxy)
                }
                .onChange(of: state.searchQuery) { _, _ in
                    scrollToSelectedItem(with: proxy)
                }
            }
        }
    }

    @ViewBuilder
    private func thumbnailContent(
        maximumHeight: CGFloat,
        thumbnailLayout: WindowSwitcherThumbnailLayout
    ) -> some View {
        let contentHeight = thumbnailContentHeight(thumbnailLayout: thumbnailLayout)
        let resolvedHeight = min(contentHeight, maximumHeight)
        let needsScrolling = contentHeight > maximumHeight

        if needsScrolling {
            ScrollViewReader { proxy in
                ScrollView(.vertical) {
                    thumbnailGrid(thumbnailLayout: thumbnailLayout)
                }
                .scrollIndicators(.visible)
                .frame(height: resolvedHeight, alignment: .top)
                .onAppear {
                    scrollToSelectedItem(with: proxy)
                }
                .onChange(of: state.selectedIndex) { _, _ in
                    scrollToSelectedItem(with: proxy)
                }
                .onChange(of: state.searchQuery) { _, _ in
                    scrollToSelectedItem(with: proxy)
                }
            }
        } else {
            thumbnailGrid(thumbnailLayout: thumbnailLayout)
                .frame(height: resolvedHeight, alignment: .top)
        }
    }

    @ViewBuilder
    private var contentBody: some View {
        switch state.settings.appearanceStyle {
        case .thumbnails:
            EmptyView()
        case .appIcons:
            iconGrid
        case .titleList:
            titleList
        case .compactWindows:
            compactList
        }
    }

    private func thumbnailGrid(
        thumbnailLayout: WindowSwitcherThumbnailLayout
    ) -> some View {
        WindowSwitcherThumbnailFlowLayout(
            spacing: thumbnailLayout.gridSpacing
        ) {
            ForEach(Array(state.items.enumerated()), id: \.element.id) { index, item in
                interactiveWindowItem(
                    item: item,
                    isSelected: index == state.selectedIndex,
                    closeAlignment: .topTrailing,
                    closePadding: EdgeInsets(top: 8, leading: 0, bottom: 0, trailing: 8)
                ) {
                    WindowSwitcherThumbnailItem(
                        item: item,
                        isSelected: index == state.selectedIndex,
                        layout: thumbnailLayout
                    )
                }
                .id(item.id)
            }
        }
        .transaction { transaction in
            transaction.animation = nil
        }
    }

    private var iconGrid: some View {
        LazyVGrid(columns: iconColumns, spacing: 8) {
            ForEach(Array(state.items.enumerated()), id: \.element.id) { index, item in
                interactiveWindowItem(
                    item: item,
                    isSelected: index == state.selectedIndex,
                    closeAlignment: .topTrailing,
                    closePadding: EdgeInsets(top: 7, leading: 0, bottom: 0, trailing: 7)
                ) {
                    WindowSwitcherIconItem(
                        item: item,
                        isSelected: index == state.selectedIndex
                    )
                }
                .id(item.id)
            }
        }
    }

    private var titleList: some View {
        VStack(spacing: 5) {
            ForEach(Array(state.items.enumerated()), id: \.element.id) { index, item in
                interactiveWindowItem(
                    item: item,
                    isSelected: index == state.selectedIndex,
                    closeAlignment: .trailing,
                    closePadding: EdgeInsets(top: 0, leading: 0, bottom: 0, trailing: 8)
                ) {
                    WindowSwitcherTitleRow(
                        item: item,
                        isSelected: index == state.selectedIndex
                    )
                }
                .id(item.id)

                selectedWindowActionBar(for: index)
            }
        }
    }

    private var compactList: some View {
        VStack(spacing: 4) {
            ForEach(Array(state.items.enumerated()), id: \.element.id) { index, item in
                interactiveWindowItem(
                    item: item,
                    isSelected: index == state.selectedIndex,
                    closeAlignment: .trailing,
                    closePadding: EdgeInsets(top: 0, leading: 0, bottom: 0, trailing: 7)
                ) {
                    WindowSwitcherCompactRow(
                        item: item,
                        isSelected: index == state.selectedIndex
                    )
                }
                .id(item.id)

                selectedWindowActionBar(for: index)
            }
        }
    }

    private var iconColumns: [GridItem] {
        Array(repeating: GridItem(.flexible(minimum: 120, maximum: 170), spacing: 8), count: 4)
    }

    private var contentMaxHeight: CGFloat {
        switch state.settings.appearanceStyle {
        case .thumbnails:
            state.settings.thumbnailSize
                .layout(itemCount: state.layoutItemCount)
                .contentHeight(forItemFrames: state.items.map(\.layoutFrame))
        case .appIcons:
            250
        case .titleList:
            252
        case .compactWindows:
            220
        }
    }

    private func thumbnailContentHeight(
        thumbnailLayout: WindowSwitcherThumbnailLayout
    ) -> CGFloat {
        thumbnailLayout.contentHeight(forItemFrames: state.items.map(\.layoutFrame))
    }

    private func interactiveWindowItem<Content: View>(
        item: WindowSwitcherPresentationItem,
        isSelected: Bool,
        closeAlignment: Alignment,
        closePadding: EdgeInsets,
        @ViewBuilder content: () -> Content
    ) -> some View {
        ZStack(alignment: closeAlignment) {
            content()
                .onTapGesture {
                    selectAndCommit(item)
                }

            if state.settings.isActionEnabled(.close),
               isSelected || hoveredItemID == item.id {
                WindowSwitcherDirectCloseButton(itemTitle: item.displayTitle) {
                    store.perform(.close, onItemID: item.id)
                }
                .padding(closePadding)
                .transition(.opacity)
            }
        }
        .contextMenu {
            exclusionContextMenu(for: item)
        }
        .onHover { isInside in
            selectOnHover(item, isInside: isInside)
        }
    }

}
