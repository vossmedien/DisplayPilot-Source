import SwiftUI

private struct MotionAwareAnimationModifier<Value: Equatable>: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let animation: Animation
    let value: Value

    func body(content: Content) -> some View {
        content.animation(
            AccessibilityPresentationPolicy.allowsAnimation(reduceMotion: reduceMotion) ? animation : nil,
            value: value
        )
    }
}

extension View {
    func displayPilotAnimation<Value: Equatable>(
        _ animation: Animation,
        value: Value
    ) -> some View {
        modifier(MotionAwareAnimationModifier(animation: animation, value: value))
    }
}
