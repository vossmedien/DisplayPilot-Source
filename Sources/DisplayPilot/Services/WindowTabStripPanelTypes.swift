import AppKit
import Combine

enum WindowTabStripPanelPresentationMode: Equatable {
    case interactive
    case frozen
    case tracking

    static func resolve(
        isFollowingLiveGeometry: Bool,
        isProgrammaticTransitionActive: Bool
    ) -> Self {
        if isProgrammaticTransitionActive { return .frozen }
        if isFollowingLiveGeometry { return .tracking }
        return .interactive
    }
}

enum WindowTabStripPanelLayering: Equatable {
    case relativeToForeignWindow
    case elevatedInsideForeignWindow

    static func resolve(placementMode: WindowTabStripPlacementMode) -> Self {
        placementMode == .compactInside
            ? .elevatedInsideForeignWindow
            : .relativeToForeignWindow
    }
}

