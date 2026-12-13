import SwiftUI

extension SnapHUDView {
    func apply(_ action: WindowSnapAction) {
        if let onSnapTarget {
            onSnapTarget(action)
        } else {
            windowLayoutStore.snapFocusedWindow(action)
            onClose()
        }
    }

    func apply(_ preset: WindowSnapPreset) {
        if let onApplyTargetPreset {
            onApplyTargetPreset(preset)
        } else {
            windowLayoutStore.applyCustomSnapPreset(preset)
            onClose()
        }
    }

    var resolvedSpaceItems: [WindowSpaceTransferItem] {
        target == nil ? windowLayoutStore.focusedWindowSpaceItems : targetSpaceItems
    }
}
