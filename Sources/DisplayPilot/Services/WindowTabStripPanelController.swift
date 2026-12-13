import AppKit
import Combine

@MainActor
final class WindowTabStripPanelController {
    let store: WindowTabGroupStore
    let onOpenSettings: () -> Void
    /// Set for a strip that shows an unfocused, on-screen stack. Such a strip
    /// is driven by `applyPassive(_:)` instead of the active presentation and
    /// never follows live geometry or selection transitions.
    let passiveGroupID: String?
    var passivePresentation: WindowTabGroupPresentation?
    var panel: NSPanel?
    var stripView: WindowTabStripContentView?
    var cancellable: AnyCancellable?
    var lastRenderedPresentation: WindowTabGroupPresentation?
    var lastRenderedNavigationState: Bool?
    var lastRenderedContentMode: WindowTabStripContentMode?
    var preferredContentWidth: CGFloat?
    var isFollowingLiveGeometry = false
    var liveGeometryPreviewFrame: CGRect?
    var isProgrammaticTransitionActive = false
    var isCompactExpanded = false
    var isPointerInside = false
    var compactExpansionTask: Task<Void, Never>?
    var compactCollapseTask: Task<Void, Never>?

    var isVisible: Bool {
        panel?.isVisible == true && (panel?.alphaValue ?? 0) > 0.01
    }
    var isTrackingGeometry: Bool { isFollowingLiveGeometry }
    var visibleFrame: CGRect? { isVisible ? panel?.frame : nil }

    func containsInteractiveSurface(at point: CGPoint) -> Bool {
        guard isVisible, let panel else { return false }
        return panel.frame.insetBy(dx: -2, dy: -2).contains(point)
    }

    init(
        store: WindowTabGroupStore,
        onOpenSettings: @escaping () -> Void = {},
        passiveGroupID: String? = nil
    ) {
        self.store = store
        self.onOpenSettings = onOpenSettings
        self.passiveGroupID = passiveGroupID
    }

    var currentPresentation: WindowTabGroupPresentation? {
        passiveGroupID == nil ? store.presentation : passivePresentation
    }

    func applyPassive(_ presentation: WindowTabGroupPresentation?) {
        passivePresentation = presentation
        refresh()
    }

    func start() {
        guard cancellable == nil else { return }
        _ = existingOrCreatePanel()
        guard passiveGroupID == nil else { return refresh() }
        cancellable = Publishers.CombineLatest(
            store.$presentation.removeDuplicates(),
            store.$isSwitching.removeDuplicates()
        ).sink { [weak self] _, isSwitching in
            guard let self else { return }
            if isSwitching {
                beginProgrammaticTransition()
            } else {
                endProgrammaticTransition()
            }
        }
        refresh()
    }

    func stop() {
        cancellable?.cancel()
        cancellable = nil
        isFollowingLiveGeometry = false
        liveGeometryPreviewFrame = nil
        isProgrammaticTransitionActive = false
        lastRenderedPresentation = nil
        lastRenderedNavigationState = nil
        lastRenderedContentMode = nil
        preferredContentWidth = nil
        compactExpansionTask?.cancel()
        compactExpansionTask = nil
        compactCollapseTask?.cancel()
        compactCollapseTask = nil
        isCompactExpanded = false
        isPointerInside = false
        panel?.level = .normal
        panel?.alphaValue = 1
        panel?.ignoresMouseEvents = false
        panel?.orderOut(nil)
    }

    func refresh() {
        // Focus/activation callbacks may briefly fail to resolve the foreign
        // window while a selection transaction is handing the shared slot to
        // its successor. Never tear down an already rendered strip in that
        // interval; the transaction will either publish its committed
        // presentation or roll the old one back.
        if isProgrammaticTransitionActive,
           currentPresentation == nil,
           lastRenderedPresentation != nil {
            return
        }
        guard let presentation = currentPresentation else {
            lastRenderedPresentation = nil
            lastRenderedNavigationState = nil
            lastRenderedContentMode = nil
            preferredContentWidth = nil
            panel?.level = .normal
            panel?.orderOut(nil)
            return
        }

        let panel = existingOrCreatePanel()
        // A selection transaction owns one atomic visual hand-off. Keep the
        // existing content and frame untouched until the new selected window,
        // persisted group and presentation have all committed.
        if isProgrammaticTransitionActive { return }
        let contentChanged = lastRenderedPresentation.map {
            $0.groupID != presentation.groupID ||
                $0.title != presentation.title ||
                $0.members != presentation.members
        } ?? true
        if contentChanged || preferredContentWidth == nil {
            preferredContentWidth = WindowTabStripLayout.preferredContentWidth(
                for: presentation
            )
        }
        let attachmentFrame = liveGeometryPreviewFrame ?? presentation.frame
        var placement = panelPlacement(
            for: presentation,
            attachedTo: attachmentFrame,
            expandsCompactPlacement: isCompactExpanded
        )
        if placement.mode == .attachedAbove, isCompactExpanded {
            isCompactExpanded = false
            placement = panelPlacement(
                for: presentation,
                attachedTo: attachmentFrame,
                expandsCompactPlacement: false
            )
        }
        let fullPlacement = placement.mode == .compactInside
            ? panelPlacement(
                for: presentation,
                attachedTo: attachmentFrame,
                expandsCompactPlacement: true
            )
            : placement
        let contentMode: WindowTabStripContentMode =
            placement.mode == .compactInside && !isCompactExpanded
                ? .compactHandle
                : .full
        let showsNavigationControls = WindowTabStripLayout.requiresNavigationControls(
            for: presentation,
            availablePanelWidth: fullPlacement.frame.width
        )
        if contentChanged ||
            lastRenderedNavigationState != showsNavigationControls ||
            lastRenderedContentMode != contentMode {
            AppIconCache.shared.prewarm(
                bundleIdentifiers: presentation.members.map(\.bundleIdentifier)
            )
            stripView?.update(
                presentation: presentation,
                showsNavigationControls: showsNavigationControls,
                contentMode: contentMode
            )
            lastRenderedNavigationState = showsNavigationControls
            lastRenderedContentMode = contentMode
        }
        lastRenderedPresentation = presentation
        if isProgrammaticTransitionActive {
            return
        }
        // Only a focused stack claims elevated in-titlebar chrome. Without
        // focus even the compact handle joins its window's normal stacking,
        // so windows covering the stack also cover its strip.
        let layering = presentation.isFocused
            ? WindowTabStripPanelLayering.resolve(placementMode: placement.mode)
            : .relativeToForeignWindow
        panel.level = layering == .elevatedInsideForeignWindow
            ? .floating
            : .normal
        applyPanelFrame(placement.frame, to: panel)
        orderPanel(
            panel,
            above: presentation.selectedWindowID,
            layering: layering
        )
    }
}
