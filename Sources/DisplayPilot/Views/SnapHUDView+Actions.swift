import SwiftUI

extension SnapHUDView {
    func apply(_ action: WindowSnapAction) {
        if let onSnapTarget {
            onSnapTarget(action)
        } else {
            Task { _ = await windowLayoutStore.snapFocusedWindowAwaitingCompletion(action) }
            onClose()
        }
    }

    func apply(_ preset: WindowSnapPreset) {
        if let onApplyTargetPreset {
            onApplyTargetPreset(preset)
        } else {
            Task { _ = await windowLayoutStore.applyCustomSnapPresetAwaitingCompletion(preset) }
            onClose()
        }
    }

    var resolvedSpaceItems: [WindowSpaceTransferItem] {
        target == nil ? windowLayoutStore.focusedWindowSpaceItems : targetSpaceItems
    }
}
