import CoreGraphics

struct WindowSwitcherHoverSelectionGate: Equatable, Sendable {
    private static let activationDistance: CGFloat = 4

    private(set) var origin: CGPoint?
    private(set) var isArmed = false

    mutating func reset(at location: CGPoint) {
        origin = location
        isArmed = false
    }

    mutating func registerMovement(to location: CGPoint) -> Bool {
        guard !isArmed else { return true }
        guard let origin else {
            reset(at: location)
            return false
        }
        let distance = hypot(location.x - origin.x, location.y - origin.y)
        if distance >= Self.activationDistance {
            isArmed = true
        }
        return isArmed
    }
}
