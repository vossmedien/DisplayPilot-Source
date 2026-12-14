import AppKit

@MainActor
extension WindowTabStripContentView {
    override func layout() {
        super.layout()
        if contentMode == .compactHandle {
            compactHandleButton.frame = bounds
            return
        }
        let outerInset = WindowTabStripLayout.outerHorizontalPadding
        let itemHeight = WindowTabStripLayout.itemHeight
        let y = floor((bounds.height - itemHeight) / 2)
        var leading = outerInset

        if showsNavigationControls {
            previousButton.frame = CGRect(
                x: leading,
                y: y,
                width: WindowTabStripLayout.navigationButtonWidth,
                height: itemHeight
            )
            leading = previousButton.frame.maxX + WindowTabStripLayout.tabSpacing
        }

        let optionsX = bounds.maxX - outerInset - WindowTabStripLayout.menuWidth
        optionsButton.frame = CGRect(
            x: optionsX,
            y: y,
            width: WindowTabStripLayout.menuWidth,
            height: itemHeight
        )

        var trailing = optionsX - WindowTabStripLayout.tabSpacing
        if showsNavigationControls {
            trailing -= WindowTabStripLayout.navigationButtonWidth
            nextButton.frame = CGRect(
                x: trailing,
                y: y,
                width: WindowTabStripLayout.navigationButtonWidth,
                height: itemHeight
            )
            trailing = nextButton.frame.minX - WindowTabStripLayout.tabSpacing
        }

        let scrollWidth = max(1, trailing - leading)
        scrollView.frame = CGRect(x: leading, y: y, width: scrollWidth, height: itemHeight)

        let widthPlan = WindowTabStripLayout.widthPlan(
            for: tabButtons.map(\.member),
            availableWidth: scrollWidth
        )
        var tabX: CGFloat = 0
        for (button, width) in zip(tabButtons, widthPlan.tabWidths) {
            button.frame = CGRect(x: tabX, y: 0, width: width, height: itemHeight)
            tabX = button.frame.maxX + WindowTabStripLayout.tabSpacing
        }
        let contentWidth = max(scrollWidth, max(0, tabX - WindowTabStripLayout.tabSpacing))
        tabContainer.frame = CGRect(x: 0, y: 0, width: contentWidth, height: itemHeight)
    }

    override func rightMouseDown(with event: NSEvent) {
        NSMenu.popUpContextMenu(makeGroupMenu(), with: event, for: self)
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let trackingAreaReference {
            removeTrackingArea(trackingAreaReference)
        }
        let area = NSTrackingArea(
            rect: bounds,
            options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
            owner: self
        )
        addTrackingArea(area)
        trackingAreaReference = area
    }

    override func mouseEntered(with event: NSEvent) {
        onPointerPresenceChanged(true)
    }

    override func mouseExited(with event: NSEvent) {
        onPointerPresenceChanged(false)
    }

    func configureAppearance() {
        material = .popover
        blendingMode = .behindWindow
        state = .active
        wantsLayer = true
        layer?.cornerRadius = 10
        layer?.cornerCurve = .continuous
        layer?.masksToBounds = true
        layer?.borderWidth = 0.5
    }

    func configureScrollView() {
        scrollView.drawsBackground = false
        scrollView.hasHorizontalScroller = false
        scrollView.hasVerticalScroller = false
        scrollView.horizontalScrollElasticity = .none
        scrollView.verticalScrollElasticity = .none
        scrollView.contentView.drawsBackground = false
        scrollView.documentView = tabContainer
    }

    func updateCompactHandle(_ presentation: WindowTabGroupPresentation) {
        let selected = presentation.members.first(where: \.isSelected)
            ?? presentation.members.first
        if let selected {
            let source = AppIconCache.shared.icon(for: selected.bundleIdentifier)
            let image = (source.copy() as? NSImage) ?? source
            image.size = CGSize(width: 14, height: 14)
            image.isTemplate = false
            compactHandleButton.image = image
        } else {
            compactHandleButton.image = NSImage(
                systemSymbolName: "rectangle.stack",
                accessibilityDescription: presentation.title
            )
        }
        compactHandleButton.title = "\(presentation.members.count)"
        compactHandleButton.font = .systemFont(ofSize: 11, weight: .semibold)
        let label = L10n.format(
            "windows.tabGroups.compactHandleHelp",
            "%@, %d Fenster. Tabs einblenden.",
            presentation.title,
            presentation.members.count
        )
        compactHandleButton.toolTip = label
        compactHandleButton.setAccessibilityLabel(label)
        compactHandleButton.menu = makeGroupMenu()
    }

    func configureUtilityButton(
        _ button: NSButton,
        symbol: String,
        help: String,
        action: Selector
    ) {
        button.title = ""
        button.image = NSImage(systemSymbolName: symbol, accessibilityDescription: help)
        button.imageScaling = .scaleProportionallyDown
        button.isBordered = false
        button.bezelStyle = .inline
        button.target = self
        button.action = action
        button.toolTip = help
        button.setAccessibilityLabel(help)
    }

    func rebuildTabs(_ members: [WindowTabGroupPresentation.Member]) {
        tabButtons.forEach { $0.removeFromSuperview() }
        tabButtons = members.map { member in
            WindowTabStripMemberButton(
                member: member,
                onSelect: { [weak self] memberID in
                    guard let self, let groupID = presentation?.groupID else { return }
                    actions.select(groupID, memberID)
                },
                onDetach: { [weak self] memberID in
                    guard let self, let groupID = presentation?.groupID else { return }
                    actions.detach(groupID, memberID)
                },
                onClose: { [weak self] memberID in
                    guard let self, let groupID = presentation?.groupID else { return }
                    actions.close(groupID, memberID)
                },
                onTearOff: { [weak self] memberID, point in
                    guard let self, let groupID = presentation?.groupID else { return }
                    actions.tearOff(groupID, memberID, point)
                },
                onOpenSettings: actions.openSettings
            )
        }
        tabButtons.forEach { tabContainer.addSubview($0) }
    }

    func revealSelectedTab() {
        guard let selected = tabButtons.first(where: { $0.member.isSelected }) else { return }
        scrollView.contentView.scrollToVisible(selected.frame.insetBy(dx: -4, dy: 0))
        scrollView.reflectScrolledClipView(scrollView.contentView)
    }
}

