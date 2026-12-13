import CoreGraphics

/// Keeps the last deliberate drag direction stable while the pointer is held
/// still at an edge. High-polling mice can otherwise replace a meaningful
/// arrival vector with sub-pixel noise before a dwell timer or release recheck.
struct WindowDragDirectionTracker: Equatable, Sendable {
    static let minimumMeaningfulDistance: CGFloat = 2

    private(set) var lastMeaningfulLocation: CGPoint?
    private(set) var lastMeaningfulVector: CGVector?

    mutating func begin(at location: CGPoint) {
        lastMeaningfulLocation = location
        lastMeaningfulVector = nil
    }

    mutating func update(
        to location: CGPoint,
        fallbackStart: CGPoint,
        minimumDistance: CGFloat = minimumMeaningfulDistance
    ) -> CGVector {
        let result = resolvedVector(
            to: location,
            fallbackStart: fallbackStart,
            minimumDistance: minimumDistance
        )
        if result.isMeaningfulMovement {
            lastMeaningfulLocation = location
            lastMeaningfulVector = result.vector
        }
        return result.vector
    }

    func vectorForRecheck(
        at location: CGPoint,
        fallbackStart: CGPoint,
        minimumDistance: CGFloat = minimumMeaningfulDistance
    ) -> CGVector {
        resolvedVector(
            to: location,
            fallbackStart: fallbackStart,
            minimumDistance: minimumDistance
        ).vector
    }

    mutating func reset() {
        lastMeaningfulLocation = nil
        lastMeaningfulVector = nil
    }

    private func resolvedVector(
        to location: CGPoint,
        fallbackStart: CGPoint,
        minimumDistance: CGFloat
    ) -> (vector: CGVector, isMeaningfulMovement: Bool) {
        let previous = lastMeaningfulLocation ?? fallbackStart
        let vector = CGVector(
            dx: location.x - previous.x,
            dy: location.y - previous.y
        )
        if hypot(vector.dx, vector.dy) >= max(0, minimumDistance) {
            return (vector, true)
        }
        if let lastMeaningfulVector {
            return (lastMeaningfulVector, false)
        }
        return (
            CGVector(
                dx: location.x - fallbackStart.x,
                dy: location.y - fallbackStart.y
            ),
            false
        )
    }
}
