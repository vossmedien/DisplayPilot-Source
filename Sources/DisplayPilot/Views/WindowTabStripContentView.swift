import AppKit

enum WindowTabStripContentMode: Equatable {
    case full
    case compactHandle
}
@MainActor
struct WindowTabStripActions {
    let select: (String, String) -> Void
    let previous: (String) -> Void
    let next: (String) -> Void
    let close: (String, String) -> Void
    let detach: (String, String) -> Void
    let tearOff: (String, String, CGPoint) -> Void
    let dissolve: (String) -> Void
    let openSettings: () -> Void
}

/// A native AppKit strip intentionally kept independent from the moving
/// foreign window. Its hierarchy changes only when tab content changes; native
/// window dragging merely changes the containing panel frame.
@MainActor
final class WindowTabStripContentView: NSVisualEffectView {
    let actions: WindowTabStripActions
    let onPointerPresenceChanged: (Bool) -> Void
    let onExpandCompactHandle: () -> Void
    let scrollView = NSScrollView()
    let tabContainer = WindowTabStripFlippedView()
    let previousButton = WindowTabStripUtilityButton()
    let nextButton = WindowTabStripUtilityButton()
    let optionsButton = WindowTabStripUtilityButton()
    let compactHandleButton = WindowTabStripUtilityButton()
    var tabButtons: [WindowTabStripMemberButton] = []
    var presentation: WindowTabGroupPresentation?
    var showsNavigationControls = false
    var contentMode: WindowTabStripContentMode = .full
    var trackingAreaReference: NSTrackingArea?

    init(
        actions: WindowTabStripActions,
        onPointerPresenceChanged: @escaping (Bool) -> Void = { _ in },
        onExpandCompactHandle: @escaping () -> Void = {}
    ) {
        self.actions = actions
        self.onPointerPresenceChanged = onPointerPresenceChanged
        self.onExpandCompactHandle = onExpandCompactHandle
        super.init(frame: .zero)
        configureAppearance()
        configureScrollView()
        configureUtilityButton(
            previousButton,
            symbol: "chevron.left",
            help: L10n.string("windows.tabGroups.previous", "Vorheriger Tab"),
            action: #selector(selectPrevious)
        )
        configureUtilityButton(
            nextButton,
            symbol: "chevron.right",
            help: L10n.string("windows.tabGroups.next", "Nächster Tab"),
            action: #selector(selectNext)
        )
        configureUtilityButton(
            optionsButton,
            symbol: "ellipsis.circle",
            help: L10n.string("windows.tabGroups.options", "Optionen für Fenstergruppe"),
            action: #selector(showOptions)
        )
        optionsButton.setAccessibilityIdentifier("window-tab-group-options")
        compactHandleButton.title = ""
        compactHandleButton.imagePosition = .imageLeading
        compactHandleButton.imageScaling = .scaleProportionallyDown
        compactHandleButton.isBordered = false
        compactHandleButton.bezelStyle = .inline
        compactHandleButton.target = self
        compactHandleButton.action = #selector(expandCompactHandle)
        compactHandleButton.setAccessibilityIdentifier("window-tab-group-handle")
        addSubview(previousButton)
        addSubview(scrollView)
        addSubview(nextButton)
        addSubview(optionsButton)
        addSubview(compactHandleButton)
        setAccessibilityElement(true)
        setAccessibilityRole(.group)
        setAccessibilityIdentifier("window-tab-strip")
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var wantsUpdateLayer: Bool { true }

    override func updateLayer() {
        super.updateLayer()
        layer?.borderColor = NSColor.separatorColor.withAlphaComponent(0.42).cgColor
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsDisplay = true
        needsLayout = true
        tabButtons.forEach { $0.refreshAppearance() }
    }

    func update(
        presentation: WindowTabGroupPresentation,
        showsNavigationControls: Bool,
        contentMode: WindowTabStripContentMode = .full
    ) {
        self.presentation = presentation
        self.showsNavigationControls = showsNavigationControls
        self.contentMode = contentMode
        setAccessibilityLabel(presentation.title)

        let memberIDs = presentation.members.map(\.id)
        if tabButtons.map(\.memberID) != memberIDs {
            rebuildTabs(presentation.members)
        } else {
            for (button, member) in zip(tabButtons, presentation.members) {
                button.update(member: member)
            }
        }

        updateCompactHandle(presentation)
        let showsFullStrip = contentMode == .full
        compactHandleButton.isHidden = showsFullStrip
        scrollView.isHidden = !showsFullStrip
        optionsButton.isHidden = !showsFullStrip
        previousButton.isHidden = !showsFullStrip || !showsNavigationControls
        nextButton.isHidden = !showsFullStrip || !showsNavigationControls
        layer?.cornerRadius = contentMode == .compactHandle
            ? WindowTabStripLayout.compactHandleHeight / 2
            : 10
        needsLayout = true
        layoutSubtreeIfNeeded()
        if showsFullStrip { revealSelectedTab() }
    }
}
