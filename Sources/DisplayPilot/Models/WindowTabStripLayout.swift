import AppKit
import Foundation

enum WindowTabStripPlacementMode: Equatable {
    case attachedAbove
    case compactInside
}
struct WindowTabStripPlacement: Equatable {
    let frame: CGRect
    let mode: WindowTabStripPlacementMode
}

struct WindowTabStripWidthPlan: Equatable {
    let tabWidths: [CGFloat]
    let requiresScrolling: Bool
}

enum WindowTabStripLayout {
    static let height: CGFloat = 36
    static let tabSpacing: CGFloat = 4
    static let tabHorizontalPadding: CGFloat = 8
    static let tabIconSize: CGFloat = 18
    static let closeButtonSize: CGFloat = 18
    static let closeAccessorySpacing: CGFloat = 4
    static let itemHeight: CGFloat = 26
    static let outerHorizontalPadding: CGFloat = 6
    static let menuWidth: CGFloat = 26
    static let navigationButtonWidth: CGFloat = 22
    static let compactHandleWidth: CGFloat = 54
    static let compactHandleHeight: CGFloat = 20
    static let tearOffThreshold: CGFloat = 7

    static let attachmentGap: CGFloat = 1
    static let compactTopInset: CGFloat = 3
    static let compactLeadingInset: CGFloat = 76
    static let compactTrailingInset: CGFloat = 4
    static let minimumTabWidth: CGFloat = 92
    private static let maximumOverflowTabWidth: CGFloat = 176

    /// Returns the width needed to render the complete title. The former hard
    /// 176-point cap truncated labels even when the container had ample room.
    /// Width reduction is now decided collectively for the complete strip.
    static func tabWidth(for member: WindowTabGroupPresentation.Member) -> CGFloat {
        // Reserve the selected (semibold) width for every tab. Measuring the
        // inactive tabs with a lighter font made the complete strip resize and
        // recenter whenever selection moved from one title to another.
        let font = NSFont.systemFont(
            ofSize: NSFont.smallSystemFontSize,
            weight: .semibold
        )
        let textWidth = ceil((member.title as NSString).size(withAttributes: [.font: font]).width)
        // Availability changes only the button opacity. Reserving conditional
        // width here made the whole strip jump when an application launched or
        // terminated even though no visible accessory was added to the tab.
        let contentWidth = tabIconSize + 6 + textWidth + closeAccessorySpacing +
            closeButtonSize + tabHorizontalPadding * 2
        return max(contentWidth, minimumTabWidth)
    }

    static func preferredContentWidth(for presentation: WindowTabGroupPresentation) -> CGFloat {
        let tabWidths = presentation.members.reduce(CGFloat.zero) { partial, member in
            partial + tabWidth(for: member)
        }
        let gaps = CGFloat(max(presentation.members.count - 1, 0)) * tabSpacing
        return outerHorizontalPadding * 2 + tabWidths + gaps + tabSpacing + menuWidth
    }

    /// Uses full titles whenever they fit. If only some labels are too long,
    /// the spare width is shared between them while short labels keep their
    /// natural size. Navigation appears only when even the minimum hit targets
    /// cannot fit; those overflow tabs retain a bounded readable preview width.
    static func widthPlan(
        for members: [WindowTabGroupPresentation.Member],
        availableWidth: CGFloat
    ) -> WindowTabStripWidthPlan {
        guard !members.isEmpty else {
            return WindowTabStripWidthPlan(tabWidths: [], requiresScrolling: false)
        }

        let naturalWidths = members.map(tabWidth(for:))
        let gaps = CGFloat(max(members.count - 1, 0)) * tabSpacing
        let availableForTabs = max(0, availableWidth - gaps)
        let naturalTotal = naturalWidths.reduce(0, +)
        if naturalTotal <= availableForTabs + 0.5 {
            return WindowTabStripWidthPlan(
                tabWidths: naturalWidths,
                requiresScrolling: false
            )
        }

        let minimumTotal = CGFloat(members.count) * minimumTabWidth
        guard minimumTotal <= availableForTabs + 0.5 else {
            return WindowTabStripWidthPlan(
                tabWidths: naturalWidths.map {
                    min($0, maximumOverflowTabWidth)
                },
                requiresScrolling: true
            )
        }

        var widths = Array(repeating: minimumTabWidth, count: members.count)
        var remaining = max(0, availableForTabs - minimumTotal)
        var expandable = naturalWidths.indices.filter {
            naturalWidths[$0] > minimumTabWidth + 0.25
        }
        while remaining > 0.25, !expandable.isEmpty {
            let share = remaining / CGFloat(expandable.count)
            var consumed: CGFloat = 0
            var stillExpandable: [Int] = []
            for index in expandable {
                let room = max(0, naturalWidths[index] - widths[index])
                let addition = min(room, share)
                widths[index] += addition
                consumed += addition
                if room - addition > 0.25 {
                    stillExpandable.append(index)
                }
            }
            guard consumed > 0.01 else { break }
            remaining = max(0, remaining - consumed)
            expandable = stillExpandable
        }

        return WindowTabStripWidthPlan(
            tabWidths: widths,
            requiresScrolling: false
        )
    }

    static func requiresNavigationControls(
        for presentation: WindowTabGroupPresentation,
        availablePanelWidth: CGFloat
    ) -> Bool {
        let fixedWidth = outerHorizontalPadding * 2 + menuWidth + tabSpacing
        return widthPlan(
            for: presentation.members,
            availableWidth: max(0, availablePanelWidth - fixedWidth)
        ).requiresScrolling
    }

    static func tearOffPreviewWidth(
        for member: WindowTabGroupPresentation.Member
    ) -> CGFloat {
        min(tabWidth(for: member), 240)
    }

    static func hasCrossedTearOffThreshold(
        from initialLocation: CGPoint,
        to currentLocation: CGPoint
    ) -> Bool {
        hypot(
            currentLocation.x - initialLocation.x,
            currentLocation.y - initialLocation.y
        ) >= tearOffThreshold
    }

    static func isOverflowing(
        _ presentation: WindowTabGroupPresentation,
        availableWidth: CGFloat
    ) -> Bool {
        preferredContentWidth(for: presentation) > availableWidth + 0.5
    }
}
