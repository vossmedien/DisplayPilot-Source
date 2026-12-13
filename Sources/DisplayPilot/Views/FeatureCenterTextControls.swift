import SwiftUI

struct FeatureCenterTextControls: View {
    @Binding var textSize: FeatureCenterTextSize

    var body: some View {
        HStack(spacing: 8) {
            Button { textSize = textSize.decreased } label: {
                Image(systemName: "textformat.size.smaller")
            }
            .keyboardShortcut("-", modifiers: .command)
            .disabled(textSize == .standard)
            .accessibilityLabel(L10n.string("feature.textSize.smaller", "Text kleiner"))
            .accessibilityIdentifier("feature-text-smaller")
            .help(L10n.string("feature.textSize.smaller.help", "Text kleiner (⌘−)"))

            FeatureCenterNativePicker(
                selection: $textSize,
                options: FeatureCenterTextSize.allCases,
                accessibilityLabel: L10n.string("feature.textSize.title", "Textgröße im Baukasten"),
                accessibilityIdentifier: "feature-text-size"
            ) { $0.title }
            .fixedSize(horizontal: true, vertical: false)
            .help(L10n.string("feature.textSize.title", "Textgröße im Baukasten"))

            Button { textSize = textSize.increased } label: {
                Image(systemName: "textformat.size.larger")
            }
            .keyboardShortcut("+", modifiers: .command)
            .disabled(textSize == .maximum)
            .accessibilityLabel(L10n.string("feature.textSize.larger", "Text größer"))
            .accessibilityIdentifier("feature-text-larger")
            .help(L10n.string("feature.textSize.larger.help", "Text größer (⌘+)"))

            Button { textSize = .standard } label: {
                Image(systemName: "arrow.counterclockwise")
            }
            .keyboardShortcut("0", modifiers: .command)
            .disabled(textSize == .standard)
            .accessibilityLabel(L10n.string("feature.textSize.reset", "Originalgröße"))
            .accessibilityIdentifier("feature-text-reset")
            .help(L10n.string("feature.textSize.reset.help", "Originalgröße (⌘0)"))
        }
        .buttonStyle(.borderless)
        .featureCenterFont(.body)
        .accessibilityElement(children: .contain)
    }
}
