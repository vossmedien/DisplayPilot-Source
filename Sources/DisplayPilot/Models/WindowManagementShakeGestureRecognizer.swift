import CoreGraphics
import Foundation

struct WindowShakeGestureRecognizer: Sendable {
    struct Configuration: Equatable, Sendable {
        var minimumSegmentDistance: CGFloat = 6
        var minimumTotalDistance: CGFloat = 140
        /// A reversal only counts when both arms actually travel this far.
        /// Small hand corrections while placing a window are not a shake.
        var minimumReversalAmplitude: CGFloat = 26
        var requiredDirectionChanges = 4
        var maximumDuration: TimeInterval = 1.1
        var maximumSegmentInterval: TimeInterval = 0.16
        /// One pointer sample can never travel this far in a real drag. A larger
        /// step is a teleport (display change with stale geometry, cursor warp
        /// or a synthetic move) and restarts the gesture instead of counting as
        /// a direction reversal.
        var maximumPlausibleSegmentDistance: CGFloat = 260
        /// A horizontal reversal must dominate the vertical movement; a drag
        /// across vertically offset displays is not a shake.
        var horizontalDominance: CGFloat = 0.85
    }

    let configuration: Configuration
    private(set) var didRecognize = false
    private var startedAt: TimeInterval?
    private var lastPoint: CGPoint?
    private var lastSegmentAt: TimeInterval?
    private var lastHorizontalDirection = 0
    private var directionChanges = 0
    private var totalDistance: CGFloat = 0
    private var armDistance: CGFloat = 0
    private var armReachedAmplitude = false
    private var pendingReversal = false

    init(configuration: Configuration = Configuration()) {
        self.configuration = configuration
    }

    mutating func begin(at point: CGPoint, timestamp: TimeInterval) {
        reset()
        guard !WindowShakeSuppression.shared.isSuppressed() else { return }
        startedAt = timestamp
        lastPoint = point
        lastSegmentAt = timestamp
    }

    @discardableResult
    mutating func record(point: CGPoint, timestamp: TimeInterval) -> Bool {
        guard !didRecognize,
              let startedAt,
              timestamp - startedAt <= configuration.maximumDuration,
              let lastPoint
        else { return false }

        // DisplayPilot's own window moves never count as a user gesture.
        guard !WindowShakeSuppression.shared.isSuppressed() else {
            reset()
            return false
        }

        let dx = point.x - lastPoint.x
        let dy = point.y - lastPoint.y
        let distance = hypot(dx, dy)
        guard distance > 0 else { return false }

        if distance > configuration.maximumPlausibleSegmentDistance {
            self.lastPoint = point
            restartArms(at: timestamp)
            return false
        }
        guard distance >= configuration.minimumSegmentDistance else { return false }
        self.lastPoint = point

        let minimumHorizontalDistance = max(configuration.minimumSegmentDistance * 0.55, 2.5)
        guard abs(dx) >= minimumHorizontalDistance,
              abs(dx) >= abs(dy) * configuration.horizontalDominance
        else { return false }

        if let lastSegmentAt,
           timestamp - lastSegmentAt > configuration.maximumSegmentInterval {
            restartArms(at: timestamp)
        }
        lastSegmentAt = timestamp
        totalDistance += abs(dx)

        let direction = dx > 0 ? 1 : -1
        if lastHorizontalDirection == 0 {
            lastHorizontalDirection = direction
            armDistance = abs(dx)
            armReachedAmplitude = false
        } else if direction == lastHorizontalDirection {
            armDistance += abs(dx)
        } else {
            // Leaving an arm only counts when that arm was substantial. The new
            // arm has to reach the amplitude as well before the turn confirms.
            pendingReversal = armReachedAmplitude
            lastHorizontalDirection = direction
            armDistance = abs(dx)
            armReachedAmplitude = false
        }

        if armDistance >= configuration.minimumReversalAmplitude, !armReachedAmplitude {
            armReachedAmplitude = true
            if pendingReversal {
                directionChanges += 1
                pendingReversal = false
            }
        }

        if directionChanges >= configuration.requiredDirectionChanges,
           totalDistance >= configuration.minimumTotalDistance {
            didRecognize = true
        }
        return didRecognize
    }

    mutating func reset() {
        didRecognize = false
        startedAt = nil
        lastPoint = nil
        lastSegmentAt = nil
        lastHorizontalDirection = 0
        directionChanges = 0
        totalDistance = 0
        armDistance = 0
        armReachedAmplitude = false
        pendingReversal = false
    }

    private mutating func restartArms(at timestamp: TimeInterval) {
        lastSegmentAt = timestamp
        lastHorizontalDirection = 0
        armDistance = 0
        armReachedAmplitude = false
        pendingReversal = false
    }

    var diagnosticDirectionChanges: Int { directionChanges }
    var diagnosticTotalDistance: CGFloat { totalDistance }

    func diagnosticElapsed(at timestamp: TimeInterval) -> TimeInterval {
        startedAt.map { max(timestamp - $0, 0) } ?? 0
    }
}

/// Blocks shake recognition while DisplayPilot moves windows itself, so its own
/// automatic restore can never be mistaken for a user gesture.
final class WindowShakeSuppression: @unchecked Sendable {
    static let shared = WindowShakeSuppression()

    private let lock = NSLock()
    private var suppressedUntilNanoseconds: UInt64 = 0

    func suppress(for seconds: TimeInterval) {
        guard seconds > 0 else { return }
        let until = DispatchTime.now().uptimeNanoseconds
            + UInt64(seconds * 1_000_000_000)
        lock.withLock {
            suppressedUntilNanoseconds = max(suppressedUntilNanoseconds, until)
        }
    }

    func isSuppressed() -> Bool {
        lock.withLock {
            DispatchTime.now().uptimeNanoseconds < suppressedUntilNanoseconds
        }
    }

    func clear() {
        lock.withLock {
            suppressedUntilNanoseconds = 0
        }
    }
}

enum WindowShakePresentationPolicy {
    nonisolated static func shouldAttemptPresentation(
        isEnabled: Bool,
        didRecognizeShake: Bool,
        secondsSinceLastPresentation: TimeInterval,
        hasBoundTarget: Bool,
        hasDragOrigin: Bool
    ) -> Bool {
        isEnabled &&
            didRecognizeShake &&
            secondsSinceLastPresentation >= 1.2 &&
            hasBoundTarget &&
            hasDragOrigin
    }
}
