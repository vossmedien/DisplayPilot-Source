import Foundation

extension WindowRecoveryService {
    func captureFocusedWindowSnapPreset(named name: String) throws -> WindowSnapPreset? {
        guard isAccessibilityTrusted(prompt: true) else {
            throw WindowRecoveryError.accessibilityPermissionRequired
        }

        guard let window = focusedWindow(),
              let currentFrame = frame(of: window),
              let screen = Self.bestScreen(for: currentFrame)
        else {
            return nil
        }

        return WindowSnapPreset(
            name: name,
            normalizedFrame: Self.normalizedFrame(currentFrame, in: screen.visibleFrame)
        )
        .normalized()
    }

    func applyFocusedWindowSnapPreset(_ preset: WindowSnapPreset) throws -> WindowSnapPresetResult {
        guard isAccessibilityTrusted(prompt: true) else {
            throw WindowRecoveryError.accessibilityPermissionRequired
        }

        let preset = preset.normalized()
        guard let window = focusedWindow(),
              let currentFrame = frame(of: window),
              let screen = Self.bestScreen(for: currentFrame)
        else {
            return WindowSnapPresetResult(preset: preset, didApply: false)
        }

        let targetFrame = Self.denormalizedFrame(preset.normalizedFrame, in: screen.visibleFrame)
        let didMove = apply(frame: targetFrame, to: window)
        recordFocusedWindowChange(window: window, originalFrame: currentFrame, didMove: didMove)
        return WindowSnapPresetResult(preset: preset, didApply: didMove)
    }
}
