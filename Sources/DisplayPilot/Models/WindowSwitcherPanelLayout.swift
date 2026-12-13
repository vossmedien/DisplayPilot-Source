import CoreGraphics
import Foundation

struct WindowSwitcherActionBarPresentation: Equatable, Sendable {
    let showsFooterBar: Bool
    let showsRowBar: Bool
    let showsDetachedSelectedBar: Bool

    init(settings: WindowSwitcherSettings) {
        guard !settings.enabledActions.isEmpty else {
            showsFooterBar = false
            showsRowBar = false
            showsDetachedSelectedBar = false
            return
        }

        showsFooterBar = settings.actionBarMode.showsFooterBar(for: settings.appearanceStyle)
        let showsSelectedWindowBar = settings.actionBarMode.showsSelectedWindowBar
        showsRowBar = showsSelectedWindowBar && (
            settings.appearanceStyle == .compactWindows ||
                settings.appearanceStyle == .titleList
        )
        showsDetachedSelectedBar = showsSelectedWindowBar && !showsRowBar
    }

    var reservesDetachedChrome: Bool {
        showsFooterBar || showsDetachedSelectedBar
    }
}

struct WindowSwitcherPanelLayout: Equatable, Sendable {
    static let tooltipReservedHeight: CGFloat = 0
    static let horizontalScreenMargin: CGFloat = 80
    static let verticalScreenMargin: CGFloat = 48
    static let minimumWidth: CGFloat = 480
    static let minimumHeight: CGFloat = 260
    static let loadingWidth: CGFloat = 480
    static let loadingHeight: CGFloat = 260
    // Header, inter-section spacing, footer and outer padding must remain fully
    // visible when the thumbnail grid is clamped to the screen height. The old
    // reservation was about one caption line too small and clipped the shortcut
    // help below the action bar on shorter visible frames.
    static let regularBaseChromeHeight: CGFloat = 168
    static let regularActionChromeHeight: CGFloat = 92
    static let compactBaseChromeHeight: CGFloat = 20
    static let compactSearchChromeHeight: CGFloat = 30
    static let compactActionChromeHeight: CGFloat = 54

    let settings: WindowSwitcherSettings
    let itemCount: Int
    var thumbnailItemFrames: [CGRect?] = []
    var isInitialLoading = false
    var hasSearchQuery = false

    var overlayWidth: CGFloat {
        Self.overlayWidth(
            for: settings,
            itemCount: itemCount,
            thumbnailItemFrames: thumbnailItemFrames
        )
    }

    var contentHeight: CGFloat {
        bodyContentHeight + chromeHeight
    }

    var bodyContentHeight: CGFloat {
        switch settings.appearanceStyle {
        case .thumbnails:
            thumbnailBodyContentHeight
        case .appIcons:
            250
        case .titleList:
            252
        case .compactWindows:
            220
        }
    }

    var chromeHeight: CGFloat {
        if settings.appearanceStyle == .compactWindows {
            return Self.compactBaseChromeHeight +
                (hasSearchQuery ? Self.compactSearchChromeHeight : 0) +
                (showsDetachedActionBar ? Self.compactActionChromeHeight : 0)
        }

        return Self.regularBaseChromeHeight +
            (showsDetachedActionBar ? Self.regularActionChromeHeight : 0)
    }

    private var thumbnailBodyContentHeight: CGFloat {
        let layout = settings.thumbnailSize.layout(itemCount: itemCount)
        return layout.contentHeight(
            forItemFrames: normalizedThumbnailItemFrames
        )
    }

    var panelHeight: CGFloat {
        contentHeight + Self.tooltipReservedHeight
    }

    func preferredPanelSize(for visibleFrame: CGRect) -> CGSize {
        let availableWidth = visibleFrame.width - Self.horizontalScreenMargin
        let availableHeight = visibleFrame.height - Self.verticalScreenMargin
        let maximumWidth = max(1, min(visibleFrame.width, availableWidth))
        let maximumHeight = max(1, min(visibleFrame.height, availableHeight))
        if isInitialLoading {
            return CGSize(
                width: min(maximumWidth, Self.loadingWidth),
                height: min(maximumHeight, Self.loadingHeight)
            )
        }
        let desiredSize: CGSize

        if settings.appearanceStyle == .thumbnails {
            let layout = resolvedThumbnailLayout(availableOverlayWidth: availableWidth)
            desiredSize = CGSize(
                width: layout.overlayWidth(forItemFrames: thumbnailItemFrames),
                height: layout.contentHeight(
                    forItemFrames: normalizedThumbnailItemFrames
                ) + chromeHeight
            )
        } else {
            desiredSize = CGSize(width: overlayWidth, height: panelHeight)
        }
        return CGSize(
            width: min(max(desiredSize.width, min(Self.minimumWidth, maximumWidth)), maximumWidth),
            height: min(desiredSize.height, maximumHeight)
        )
    }

    func resolvedThumbnailLayout(availableOverlayWidth: CGFloat) -> WindowSwitcherThumbnailLayout {
        settings.thumbnailSize
            .layout(itemCount: itemCount)
            .fitted(
                toOverlayWidth: availableOverlayWidth,
                itemFrames: thumbnailItemFrames
            )
    }

    private var normalizedThumbnailItemFrames: [CGRect?] {
        thumbnailItemFrames.isEmpty
            ? Array(repeating: nil, count: max(itemCount, 1))
            : thumbnailItemFrames
    }

    private var showsDetachedActionBar: Bool {
        WindowSwitcherActionBarPresentation(settings: settings).reservesDetachedChrome
    }

    static func overlayWidth(for settings: WindowSwitcherSettings, itemCount: Int) -> CGFloat {
        overlayWidth(for: settings, itemCount: itemCount, thumbnailItemFrames: [])
    }

    static func overlayWidth(
        for settings: WindowSwitcherSettings,
        itemCount: Int,
        thumbnailItemFrames: [CGRect?]
    ) -> CGFloat {
        switch settings.appearanceStyle {
        case .thumbnails:
            let layout = settings.thumbnailSize.layout(itemCount: itemCount)
            return layout.overlayWidth(forItemFrames: thumbnailItemFrames)
        case .appIcons:
            return 620
        case .titleList:
            return 560
        case .compactWindows:
            return 430
        }
    }
}
