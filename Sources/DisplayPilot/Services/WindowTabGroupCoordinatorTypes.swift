import AppKit
import CoreGraphics
import Foundation

@MainActor
protocol WindowTabGroupNativeDragTracking: AnyObject {
    func ownsInteractiveSurface(at pointerLocation: CGPoint) -> Bool
    func nativeDragTarget(at pointerLocation: CGPoint, receivingWindowID: CGWindowID?) -> WindowActionTarget?
    func mergeDestination(at pointerLocation: CGPoint) -> WindowActionTarget?
    func beginNativeDrag(of target: WindowActionTarget, at pointerLocation: CGPoint)
    func updateNativeDrag(to pointerLocation: CGPoint)
    func endNativeDrag(at pointerLocation: CGPoint)
    func cancelNativeDrag()
}

struct WindowTabGroupDragPerformance: Equatable, Sendable {
    let durationMilliseconds: Int
    let inputSampleCount: Int
    let panelFrameUpdateCount: Int
}

struct WindowTabGroupGeometryPerformance: Equatable, Sendable {
    let durationMilliseconds: Int
    let eventSampleCount: Int
    let panelFrameUpdateCount: Int
}
