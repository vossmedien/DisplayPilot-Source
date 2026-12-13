import SwiftUI

struct ClipboardShelfContent: View {
    @ObservedObject var store: ClipboardShelfStore
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var viewportPointerLocation: CGPoint?
    @State private var shelfViewportWidth: CGFloat = 0
    @State private var edgeScrollSession: ClipboardShelfEdgeScrollTarget?
    @State private var isEntryDragActive = false
    @State private var isNativeScrollActive = false
    @State private var scrollMetrics = ClipboardShelfScrollMetricsSession()
    @State private var revealCadence = ClipboardShelfRevealCadence()
    private let edgeScrollPolicy = ClipboardShelfEdgeScrollPolicy()
    private let monotonicNow = ContinuousSecondsClock.makeNow()
    var body: some View {
        Group {
            switch store.loadState {
            case .disabled: disabledState
            case .protectedLocked: ClipboardShelfProtectedLockedView(store: store)
            case .loading: ClipboardShelfSkeleton(style: store.settings.overlayStyle)
            case .ready: shelf
            case .empty: emptyState
            case .failed: failedState
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onGeometryChange(for: CGFloat.self) { geometry in
            geometry.size.width
        } action: { width in
            shelfViewportWidth = width
        }
        .onContinuousHover(coordinateSpace: .local) { phase in
            updateViewportHover(phase, viewportWidth: shelfViewportWidth)
        }
    }
    private var shelf: some View {
        GeometryReader { viewportGeometry in
            let cardWidth = ClipboardShelfMetrics.cardWidth(
                for: store.settings.overlayStyle,
                itemCount: store.cells.count,
                viewportWidth: viewportGeometry.size.width
            )
            ScrollViewReader { proxy in
                ScrollView(.horizontal) {
                    LazyHStack(spacing: ClipboardShelfMetrics.itemSpacing) {
                        ForEach(store.cells) { cell in
                            ClipboardShelfCard(
                                cell: cell,
                                store: store,
                                style: store.settings.overlayStyle,
                                showsSourceApplication: store.settings.showsSourceApplication,
                                isSelected: store.selectedItemID == cell.id,
                                quickPasteNumber: quickPasteNumber(for: cell.id),
                                viewportWidth: viewportGeometry.size.width,
                                cardWidth: cardWidth,
                                dragPayload: store.dragPayload(for: cell.id),
                                isDragSessionActive: isEntryDragActive,
                                isNativeScrollActive: isNativeScrollActive
                            ) {
                                store.select(cell.id)
                            } onEdgeHoverChange: { direction in
                                updateEdgeSession(
                                    for: cell.id,
                                    direction: direction
                                )
                            } onDragSessionChange: { active in
                                isEntryDragActive = active
                                if !active {
                                    edgeScrollSession = nil
                                    viewportPointerLocation = nil
                                }
                            }
                            .id(cell.id)
                            .onAppear { store.cardBecameVisible(cell.id) }
                            .onDisappear { store.cardBecameHidden(cell.id) }
                        }
                    }
                    .padding(ClipboardShelfMetrics.contentPadding)
                }
                .contentShape(Rectangle())
                .coordinateSpace(name: ClipboardShelfCoordinateSpace.viewport)
                .scrollIndicators(.hidden)
                .onScrollPhaseChange { _, phase in
                    updateScrollPhase(isScrolling: phase.isScrolling)
                }
                .onScrollGeometryChange(for: CGFloat.self) { geometry in
                    geometry.contentOffset.x
                } action: { _, _ in
                    recordScrollFrame()
                }
                .onChange(of: store.selectionRevealRequest) { _, request in
                    guard let request else { return }
                    reveal(request.itemID, using: proxy)
                }
                .task(id: edgeScrollSession) {
                    guard isEntryDragActive, let session = edgeScrollSession else { return }
                    await runEdgeScrollSession(
                        session,
                        viewportWidth: viewportGeometry.size.width,
                        using: proxy
                    )
                }
            }
        }
    }

    private func updateScrollPhase(isScrolling: Bool) {
        guard isScrolling != scrollMetrics.isActive else { return }
        isNativeScrollActive = isScrolling
        if isScrolling {
            scrollMetrics.begin(at: monotonicNow())
            DisplayPilotPerformanceTracer.event("Clipboard-Scroll-Started")
        } else {
            DisplayPilotPerformanceTracer.finishClipboardScrollSession(samples: scrollMetrics.finish())
        }
    }

    private func recordScrollFrame() {
        guard let milliseconds = scrollMetrics.record(at: monotonicNow()) else { return }
        DisplayPilotPerformanceTracer.recordClipboardScrollFrame(milliseconds: milliseconds)
    }

    private func quickPasteNumber(for itemID: String) -> Int? {
        store.cells.prefix(9).firstIndex(where: { $0.id == itemID }).map { $0 + 1 }
    }
    private func updateEdgeSession(
        for itemID: String,
        direction: ClipboardShelfEdgeScrollDirection?
    ) {
        guard let direction else {
            if let activeDirection = edgeScrollSession?.direction,
               pointerRetains(activeDirection, viewportWidth: shelfViewportWidth) {
                return
            }
            edgeScrollSession = nil
            return
        }
        guard isEntryDragActive else {
            edgeScrollSession = nil
            return
        }
        guard direction != edgeScrollSession?.direction else { return }
        let targetItemID = edgeScrollPolicy.adjacentItem(
            after: itemID,
            direction: direction,
            orderedItemIDs: store.orderedCellIDs
        )
        edgeScrollSession = targetItemID.map {
            ClipboardShelfEdgeScrollTarget(itemID: $0, direction: direction)
        }
    }
    private func updateViewportHover(
        _ phase: HoverPhase,
        viewportWidth: CGFloat
    ) {
        switch phase {
        case .active(let location):
            guard isEntryDragActive else {
                if viewportPointerLocation != nil { viewportPointerLocation = nil }
                return
            }
            viewportPointerLocation = location
            guard let direction = edgeScrollSession?.direction else { return }
            if !edgeScrollPolicy.retainsScroll(
                direction: direction,
                pointerX: location.x,
                viewportWidth: viewportWidth
            ) {
                edgeScrollSession = nil
            }
        case .ended:
            viewportPointerLocation = nil
            edgeScrollSession = nil
        }
    }
    private func runEdgeScrollSession(
        _ session: ClipboardShelfEdgeScrollTarget,
        viewportWidth: CGFloat,
        using proxy: ScrollViewProxy
    ) async {
        do {
            try await Task.sleep(for: .milliseconds(220))
        } catch {
            return
        }
        var targetItemID: String? = session.itemID
        while !Task.isCancelled,
              isEntryDragActive,
              edgeScrollSession?.direction == session.direction,
              pointerRetains(session.direction, viewportWidth: viewportWidth),
              let itemID = targetItemID {
            scroll(
                to: ClipboardShelfEdgeScrollTarget(itemID: itemID, direction: session.direction),
                using: proxy
            )
            do {
                try await Task.sleep(for: .milliseconds(230))
            } catch {
                return
            }
            targetItemID = edgeScrollPolicy.adjacentItem(
                after: itemID,
                direction: session.direction,
                orderedItemIDs: store.orderedCellIDs
            )
        }
        if targetItemID == nil, edgeScrollSession?.direction == session.direction {
            edgeScrollSession = nil
        }
    }
    private func pointerRetains(
        _ direction: ClipboardShelfEdgeScrollDirection,
        viewportWidth: CGFloat
    ) -> Bool {
        guard let pointer = viewportPointerLocation else { return false }
        return edgeScrollPolicy.retainsScroll(
            direction: direction,
            pointerX: pointer.x,
            viewportWidth: viewportWidth
        )
    }
    private func reveal(_ itemID: String, using proxy: ScrollViewProxy) {
        let shouldAnimate = revealCadence.shouldAnimate(at: monotonicNow())
        if reduceMotion || !shouldAnimate {
            proxy.scrollTo(itemID, anchor: .center)
        } else {
            withAnimation(.snappy(duration: 0.10)) {
                proxy.scrollTo(itemID, anchor: .center)
            }
        }
    }
    private func scroll(to target: ClipboardShelfEdgeScrollTarget, using proxy: ScrollViewProxy) {
        let anchor: UnitPoint = target.direction == .previous ? .leading : .trailing
        if reduceMotion {
            proxy.scrollTo(target.itemID, anchor: anchor)
        } else {
            withAnimation(.easeOut(duration: 0.16)) {
                proxy.scrollTo(target.itemID, anchor: anchor)
            }
        }
    }

}
