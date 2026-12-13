import AppKit
import SwiftUI

private struct FeatureCenterTextSizeKey: EnvironmentKey {
    static let defaultValue = FeatureCenterTextSize.standard
}

extension EnvironmentValues {
    var featureCenterTextSize: FeatureCenterTextSize {
        get { self[FeatureCenterTextSizeKey.self] }
        set { self[FeatureCenterTextSizeKey.self] = newValue }
    }
}

extension View {
    func featureCenterFont(
        _ style: Font.TextStyle,
        weight: Font.Weight? = nil,
        design: Font.Design? = nil
    ) -> some View {
        modifier(FeatureCenterFont(style: style, weight: weight, design: design))
    }

    func featureCenterFont(
        size: CGFloat,
        weight: Font.Weight = .regular,
        design: Font.Design = .default
    ) -> some View {
        modifier(FeatureCenterFont(pointSize: size, weight: weight, design: design))
    }
}

private struct FeatureCenterFont: ViewModifier {
    @Environment(\.featureCenterTextSize) private var textSize
    var style: Font.TextStyle = .body
    var pointSize: CGFloat? = nil
    var weight: Font.Weight? = nil
    var design: Font.Design? = nil

    func body(content: Content) -> some View {
        content.font(resolvedFont)
    }

    private var resolvedFont: Font {
        if let pointSize {
            return .system(size: pointSize * textSize.scale, weight: weight, design: design)
        }
        guard textSize != .standard else {
            return .system(style, design: design, weight: weight)
        }
        return .system(
            size: NSFont.preferredFont(forTextStyle: appKitStyle, options: [:]).pointSize * textSize.scale,
            weight: weight ?? (style == .headline ? .bold : .regular),
            design: design
        )
    }

    private var appKitStyle: NSFont.TextStyle {
        switch style {
        case .largeTitle: .largeTitle
        case .title: .title1
        case .title2: .title2
        case .title3: .title3
        case .headline: .headline
        case .subheadline: .subheadline
        case .body: .body
        case .callout: .callout
        case .footnote: .footnote
        case .caption: .caption1
        case .caption2: .caption2
        default: .body
        }
    }
}
