import CoreGraphics
import Foundation

struct WindowDragSnapEventSample: Sendable {
    let typeRawValue: UInt32
    let location: CGPoint
    let flagsRawValue: UInt64
    let timestamp: TimeInterval
    let undoSnapshot: WindowGestureUndoSnapshot?
    let shakeSnapshot: WindowShakeGestureRecognizer?

    var type: CGEventType { CGEventType(rawValue: typeRawValue) ?? .null }
}

struct WindowDragSnapDeliveryMetrics: Equatable, Sendable {
    let rawSampleCount: Int
    let coalescedDragSampleCount: Int
    let deliveredSampleCount: Int
    let maximumQueueDepth: Int
}

struct WindowDragSnapInputSnapshot: Equatable, Sendable {
    let isPointerGestureActive: Bool
    let flagsRawValue: UInt64
    let location: CGPoint?
}

/// Bounds main-actor work under high-polling-rate mice. Consecutive drag
/// samples collapse to the newest location, while down/up and modifier
/// boundaries remain in order. Shake recognition retains every raw sample.
final class WindowDragSnapEventDeliveryQueue: @unchecked Sendable {
    private let lock = NSLock()
    private var samples: [WindowDragSnapEventSample] = []
    private var isDrainScheduled = false
    private var rawSampleCount = 0
    private var coalescedDragSampleCount = 0
    private var deliveredSampleCount = 0
    private var maximumQueueDepth = 0
    private var shakeRecognizer = WindowShakeGestureRecognizer()

    func enqueue(
        type: CGEventType,
        location: CGPoint,
        flagsRawValue: UInt64,
        timestamp: TimeInterval,
        undoSnapshot: WindowGestureUndoSnapshot? = nil
    ) -> Bool {
        lock.withLock {
            if type == .leftMouseDown {
                rawSampleCount = 0
                coalescedDragSampleCount = 0
                deliveredSampleCount = 0
                maximumQueueDepth = 0
                shakeRecognizer.begin(at: location, timestamp: timestamp)
            } else if type == .leftMouseDragged {
                shakeRecognizer.record(point: location, timestamp: timestamp)
            } else if type == .leftMouseUp {
                shakeRecognizer.reset()
            }
            rawSampleCount += 1
            let sample = WindowDragSnapEventSample(
                typeRawValue: type.rawValue,
                location: location,
                flagsRawValue: flagsRawValue,
                timestamp: timestamp,
                undoSnapshot: undoSnapshot,
                shakeSnapshot: type == .leftMouseDragged ? shakeRecognizer : nil
            )
            if type == .leftMouseDragged,
               samples.last?.type == .leftMouseDragged {
                samples[samples.count - 1] = sample
                coalescedDragSampleCount += 1
            } else {
                samples.append(sample)
            }
            maximumQueueDepth = max(maximumQueueDepth, samples.count)
            guard !isDrainScheduled else { return false }
            isDrainScheduled = true
            return true
        }
    }

    func dequeue() -> WindowDragSnapEventSample? {
        lock.withLock {
            guard !samples.isEmpty else {
                isDrainScheduled = false
                return nil
            }
            deliveredSampleCount += 1
            return samples.removeFirst()
        }
    }

    func metricsSnapshot() -> WindowDragSnapDeliveryMetrics {
        lock.withLock {
            WindowDragSnapDeliveryMetrics(
                rawSampleCount: rawSampleCount,
                coalescedDragSampleCount: coalescedDragSampleCount,
                deliveredSampleCount: deliveredSampleCount,
                maximumQueueDepth: maximumQueueDepth
            )
        }
    }

    func reset() {
        lock.withLock {
            samples.removeAll(keepingCapacity: true)
            isDrainScheduled = false
            rawSampleCount = 0
            coalescedDragSampleCount = 0
            deliveredSampleCount = 0
            maximumQueueDepth = 0
            shakeRecognizer.reset()
        }
    }
}

final class WindowDragSnapEventTapState: @unchecked Sendable {
    private let lock = NSLock()
    private let cursorWarper: @Sendable (CGPoint) -> Void
    private var keepsDragSnapOnStartDisplayWithModifier = true
    private var dragToEdgeThreshold: CGFloat = 18
    private var geometries: [WindowDragSnapScreenGeometry] = []
    private var dragStartVisibleFrame: CGRect?
    private var mouseDownTime: TimeInterval?
    private var allowsDisplayLock = false
    private var latestFlagsRawValue: UInt64 = 0
    private var latestLocation: CGPoint?

    init(cursorWarper: @escaping @Sendable (CGPoint) -> Void = { CGWarpMouseCursorPosition($0) }) {
        self.cursorWarper = cursorWarper
    }

    func configure(settings: WindowManagementSettings, geometries: [WindowDragSnapScreenGeometry]) {
        lock.withLock {
            keepsDragSnapOnStartDisplayWithModifier = settings.locksDragSnapToStartDisplay
            dragToEdgeThreshold = CGFloat(settings.effectiveDragToEdgeThreshold)
            self.geometries = geometries
        }
    }

    func reset() {
        lock.withLock {
            dragStartVisibleFrame = nil
            mouseDownTime = nil
            allowsDisplayLock = false
            latestFlagsRawValue = 0
            latestLocation = nil
        }
    }

    func inputSnapshot(startedAt timestamp: TimeInterval? = nil) -> WindowDragSnapInputSnapshot {
        lock.withLock {
            WindowDragSnapInputSnapshot(
                isPointerGestureActive: mouseDownTime != nil && (timestamp == nil || mouseDownTime == timestamp),
                flagsRawValue: latestFlagsRawValue,
                location: latestLocation
            )
        }
    }

    func confirmWindowMove(startedAt timestamp: TimeInterval) {
        lock.withLock {
            if mouseDownTime == timestamp { allowsDisplayLock = true }
        }
    }

    func prepare(_ event: CGEvent, type: CGEventType, timestamp: TimeInterval = 0) -> CGPoint {
        lock.withLock {
            let appKitLocation = WindowDragSnapCoordinateMapper.appKitPoint(
                fromQuartz: event.location,
                geometries: geometries
            )

            switch type {
            case .leftMouseDown:
                mouseDownTime = timestamp
                allowsDisplayLock = false
                latestFlagsRawValue = event.flags.rawValue
                latestLocation = appKitLocation
                dragStartVisibleFrame = visibleFrame(containingOrNear: appKitLocation)
            case .leftMouseDragged, .flagsChanged:
                guard mouseDownTime != nil else { return appKitLocation }
                latestFlagsRawValue = event.flags.rawValue
                latestLocation = appKitLocation
                if type == .leftMouseDragged,
                   let clampedLocation = lockedDisplayLocation(for: appKitLocation, flags: event.flags),
                   clampedLocation != appKitLocation {
                    let quartzLocation = WindowDragSnapCoordinateMapper.quartzPoint(
                        fromAppKit: clampedLocation,
                        geometries: geometries
                    )
                    event.location = quartzLocation
                    cursorWarper(quartzLocation)
                    latestLocation = clampedLocation
                    return clampedLocation
                }
            case .leftMouseUp:
                latestFlagsRawValue = event.flags.rawValue
                latestLocation = appKitLocation
                mouseDownTime = nil
                dragStartVisibleFrame = nil
            default:
                break
            }

            return appKitLocation
        }
    }

    private func lockedDisplayLocation(for location: CGPoint, flags: CGEventFlags) -> CGPoint? {
        guard allowsDisplayLock, keepsDragSnapOnStartDisplayWithModifier,
              flags.contains(.maskCommand),
              let dragStartVisibleFrame
        else {
            return nil
        }

        return WindowDragSnapTargetResolver.clampedPoint(location, to: dragStartVisibleFrame, inset: edgeGuardInset)
    }

    private var edgeGuardInset: CGFloat {
        min(max(dragToEdgeThreshold * 0.5, 6), dragToEdgeThreshold)
    }

    private func visibleFrame(containingOrNear point: CGPoint) -> CGRect? {
        if let containing = geometries.first(where: { $0.visibleFrame.insetBy(dx: -2, dy: -2).contains(point) }) {
            return containing.visibleFrame
        }

        return geometries
            .filter { $0.appKitFrame.insetBy(dx: -2, dy: -2).contains(point) }
            .map(\.visibleFrame)
            .first
    }
}
