import AppKit
import SwiftUI

private struct GlassPanelModifier: ViewModifier {
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast
    let cornerRadius: CGFloat

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        Group {
            if AccessibilityPresentationPolicy.usesOpaqueSurface(
                reduceTransparency: reduceTransparency
            ) {
                content
                    .padding(1)
                    .background(Color(nsColor: .windowBackgroundColor), in: shape)
            } else {
                content
                    .padding(1)
                    .background(.regularMaterial, in: shape)
                    .glassEffect(.regular, in: shape)
            }
        }
        .overlay {
            shape.stroke(
                .primary.opacity(contrast == .increased ? 0.42 : 0.12),
                lineWidth: contrast == .increased ? 1.5 : 1
            )
        }
    }
}

extension View {
    func glassPanel(cornerRadius: CGFloat = 22) -> some View {
        modifier(GlassPanelModifier(cornerRadius: cornerRadius))
    }
}
