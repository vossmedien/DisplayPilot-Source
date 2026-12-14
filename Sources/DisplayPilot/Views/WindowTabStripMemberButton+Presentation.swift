import AppKit

@MainActor
extension WindowTabStripMemberButton {
    func update(member: WindowTabGroupPresentation.Member) {
        self.member = member
        titleLabel.stringValue = member.title
        titleLabel.font = .systemFont(
            ofSize: NSFont.smallSystemFontSize,
            weight: member.isSelected ? .semibold : .regular
        )
        iconView.image = appIcon(bundleIdentifier: member.bundleIdentifier)
        alphaValue = member.isAvailable ? 1 : 0.52
        toolTip = L10n.format(
            "windows.tabGroups.tabHelp",
            "%@ aktivieren. Zum Lösen aus der Leiste ziehen oder rechtsklicken.",
            member.title
        )
        let closeHelp = L10n.format(
            "windows.tabGroups.closeHelp",
            "Fenster schließen: %@",
            member.title
        )
        closeButton.toolTip = closeHelp
        closeButton.setAccessibilityLabel(closeHelp)
        closeButton.setAccessibilityIdentifier("window-tab-group-close-\(member.id)")
        closeButton.isEnabled = member.isAvailable
        setAccessibilityRole(.radioButton)
        setAccessibilityLabel(member.title)
        setAccessibilityValue(member.isSelected
            ? L10n.string("windows.tabGroups.selectedValue", "Ausgewählt")
            : "")
        setAccessibilityIdentifier("window-tab-group-member-\(member.id)")
        updateCloseVisibility()
        needsLayout = true
        needsDisplay = true
    }

    func refreshAppearance() {
        closeButton.contentTintColor = .secondaryLabelColor
        needsDisplay = true
    }

    func updateCloseVisibility() {
        closeButton.isHidden = !member.isAvailable || (!member.isSelected && !isHovered)
    }

    func appIcon(bundleIdentifier: String) -> NSImage {
        let source = AppIconCache.shared.icon(for: bundleIdentifier)
        let image = (source.copy() as? NSImage) ?? source
        image.size = CGSize(
            width: WindowTabStripLayout.tabIconSize,
            height: WindowTabStripLayout.tabIconSize
        )
        image.isTemplate = false
        return image
    }

    @objc func activateMember() {
        guard member.isAvailable else { return }
        onSelect(member.id)
    }

    @objc func closeMember() {
        guard member.isAvailable else { return }
        onClose(member.id)
    }

    @objc func detachMember() {
        onDetach(member.id)
    }

    @objc func openSettings() {
        onOpenSettings()
    }
}

