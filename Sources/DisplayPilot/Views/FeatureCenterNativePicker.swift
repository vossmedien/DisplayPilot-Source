import AppKit
import SwiftUI

struct FeatureCenterNativePicker<Value: Hashable>: NSViewRepresentable {
    @Environment(\.featureCenterTextSize) private var textSize
    @Environment(\.isEnabled) private var isEnabled
    @Binding var selection: Value
    let options: [Value]
    let accessibilityLabel: String
    let accessibilityIdentifier: String
    let title: (Value) -> String

    func makeCoordinator() -> FeatureCenterNativePickerCoordinator {
        FeatureCenterNativePickerCoordinator()
    }

    func makeNSView(context: Context) -> FeatureCenterPopUpButton {
        let button = FeatureCenterPopUpButton(frame: .zero, pullsDown: false)
        button.captureStandardBezelStyle()
        button.autoenablesItems = false
        button.target = context.coordinator
        button.action = #selector(FeatureCenterNativePickerCoordinator.selectItem(_:))
        button.setContentCompressionResistancePriority(.required, for: .horizontal)
        button.setContentCompressionResistancePriority(.required, for: .vertical)
        return button
    }

    func updateNSView(_ button: FeatureCenterPopUpButton, context: Context) {
        let values = options
        let binding = $selection
        context.coordinator.onSelection = { index in
            guard values.indices.contains(index) else { return }
            let value = values[index]
            if binding.wrappedValue != value { binding.wrappedValue = value }
        }

        let titles = options.map(title)
        if button.itemTitles != titles {
            let menu = NSMenu()
            menu.autoenablesItems = false
            // NSPopUpButton's title-based insertion can collapse equal titles.
            // Keep one native menu item per value, even after localization.
            for title in titles {
                menu.addItem(NSMenuItem(title: title, action: nil, keyEquivalent: ""))
            }
            button.menu = menu
            button.invalidateIntrinsicContentSize()
        }
        button.applyTextSize(textSize)
        if let index = options.firstIndex(of: selection) {
            if button.indexOfSelectedItem != index { button.selectItem(at: index) }
        } else {
            button.select(nil)
        }
        button.isEnabled = isEnabled && !options.isEmpty
        button.setAccessibilityLabel(accessibilityLabel)
        button.setAccessibilityIdentifier(accessibilityIdentifier)
        button.identifier = NSUserInterfaceItemIdentifier(accessibilityIdentifier)
    }

    func sizeThatFits(
        _ proposal: ProposedViewSize,
        nsView: FeatureCenterPopUpButton,
        context: Context
    ) -> CGSize? {
        let intrinsic = nsView.intrinsicContentSize
        let width = proposal.width.flatMap { $0.isFinite ? $0 : nil } ?? intrinsic.width
        // Report the full minimum width so ViewThatFits can move controls onto
        // separate rows instead of making the selected title disappear.
        return CGSize(width: max(width, intrinsic.width), height: intrinsic.height)
    }

    static func dismantleNSView(_ button: FeatureCenterPopUpButton, coordinator: FeatureCenterNativePickerCoordinator) {
        button.target = nil
        button.action = nil
        coordinator.onSelection = nil
    }
}

@MainActor
final class FeatureCenterNativePickerCoordinator: NSObject {
    var onSelection: ((Int) -> Void)?

    @objc func selectItem(_ sender: NSPopUpButton) {
        guard sender.isEnabled, sender.indexOfSelectedItem >= 0 else { return }
        onSelection?(sender.indexOfSelectedItem)
    }
}

final class FeatureCenterPopUpButton: NSPopUpButton {
    private var textScale: CGFloat = 1
    private var standardBezelStyle: NSButton.BezelStyle = .push

    func captureStandardBezelStyle() {
        standardBezelStyle = bezelStyle
    }

    func applyTextSize(_ size: FeatureCenterTextSize) {
        let updatedFont = NSFont.systemFont(ofSize: 13 * size.scale)
        let updatedBezel = size == .standard ? standardBezelStyle : .flexiblePush
        let changed = font != updatedFont || bezelStyle != updatedBezel || textScale != size.scale
        textScale = size.scale
        if font != updatedFont { font = updatedFont }
        if menu?.font != updatedFont { menu?.font = updatedFont }
        if bezelStyle != updatedBezel { bezelStyle = updatedBezel }
        if changed {
            invalidateIntrinsicContentSize()
            needsDisplay = true
        }
    }

    override var intrinsicContentSize: NSSize {
        let native = super.intrinsicContentSize
        guard textScale > 1, let font else { return native }
        let widestTitle = itemTitles.reduce(CGFloat.zero) { width, title in
            max(width, (title as NSString).size(withAttributes: [.font: font]).width)
        }
        let lineHeight = ceil(font.ascender - font.descender + font.leading)
        return NSSize(
            width: max(native.width, ceil(widestTitle) + 30 * textScale),
            height: max(native.height, max(24 * textScale, lineHeight + 8 * textScale))
        )
    }
}
