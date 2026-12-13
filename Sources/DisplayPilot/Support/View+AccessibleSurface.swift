import AppKit
import SwiftUI

enum AccessibilityPresentationPolicy {
    static func allowsAnimation(reduceMotion: Bool) -> Bool { !reduceMotion }

    static func usesOpaqueSurface(reduceTransparency: Bool) -> Bool {
        reduceTransparency
    }

    static func borderWidth(increasedContrast: Bool) -> CGFloat {
        increasedContrast ? 2 : 0.5
    }

    static func borderOpacity(increasedContrast: Bool) -> Double {
        increasedContrast ? 0.62 : 0.12
    }
}

private struct AccessibleSurfaceModifier: ViewModifier {
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast
    let cornerRadius: CGFloat
    let accent: Color?

    func body(content: Content) -> some View {
        let increasedContrast = contrast == .increased
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        content
            .background(surfaceStyle, in: shape)
            .overlay {
                shape.stroke(
                    (accent ?? .primary).opacity(
                        AccessibilityPresentationPolicy.borderOpacity(
                            increasedContrast: increasedContrast
                        )
                    ),
                    lineWidth: AccessibilityPresentationPolicy.borderWidth(
                        increasedContrast: increasedContrast
                    )
                )
            }
    }

    private var surfaceStyle: AnyShapeStyle {
        if AccessibilityPresentationPolicy.usesOpaqueSurface(
            reduceTransparency: reduceTransparency
        ) {
            return AnyShapeStyle(Color(nsColor: .windowBackgroundColor))
        }
        return AnyShapeStyle(.thinMaterial)
    }
}

extension View {
    func displayPilotAccessibleSurface(
        cornerRadius: CGFloat,
        accent: Color? = nil
    ) -> some View {
        modifier(AccessibleSurfaceModifier(cornerRadius: cornerRadius, accent: accent))
    }
}
