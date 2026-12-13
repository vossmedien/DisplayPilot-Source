import Foundation

struct ScreenDimmingPresentation: Equatable {
    let overlayAlpha: Double
    let obscuresCursor: Bool

    var requiresOverlay: Bool {
        overlayAlpha > 0.01
    }

    var ignoresMouseEvents: Bool {
        !obscuresCursor
    }

    /// The cursor shield turns a display at brightness 0 into a dead zone: no
    /// pointer, no clicks. Where it is not allowed, because it would lock the
    /// pointer out of the whole Mac, the overlay stays black but keeps passing
    /// input through.
    init(brightness: Double, allowsCursorShield: Bool) {
        overlayAlpha = 1 - min(max(brightness, 0), 1)
        obscuresCursor = Self.isDark(brightness: brightness) && allowsCursorShield
    }

    static func isDark(brightness: Double) -> Bool {
        brightness <= 0.0001
    }
}
