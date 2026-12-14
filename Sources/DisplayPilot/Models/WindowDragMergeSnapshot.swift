import AppKit
import CoreGraphics
import Foundation

/// Immutable WindowServer inventory captured once for a native title-bar drag.
/// Hit testing this value never contacts WindowServer or another application.
struct WindowDragMergeSnapshot: Equatable, Sendable {
    struct Entry: Equatable, Sendable {
        let stackingIndex: Int
        let windowID: CGWindowID
        let processIdentifier: pid_t
        let frame: CGRect
        let windowTitle: String
        let windowLayer: Int

        init(
            stackingIndex: Int,
            windowID: CGWindowID,
            processIdentifier: pid_t,
            frame: CGRect,
            windowTitle: String,
            windowLayer: Int = 0
        ) {
            self.stackingIndex = stackingIndex
            self.windowID = windowID
            self.processIdentifier = processIdentifier
            self.frame = frame
            self.windowTitle = windowTitle
            self.windowLayer = windowLayer
        }
    }

    let entries: [Entry]

    init(entries: [Entry]) {
        self.entries = entries
    }

    nonisolated static func capture(
        geometries: [WindowDragSnapScreenGeometry],
        excludingProcessIdentifier: pid_t,
        includingWindowID: CGWindowID? = nil
    ) -> WindowDragMergeSnapshot {
        guard let rawWindows = CGWindowListCopyWindowInfo(
            includingWindowID == nil
                ? [.optionOnScreenOnly, .excludeDesktopElements]
                : [.optionIncludingWindow],
            includingWindowID ?? kCGNullWindowID
        ) as? [[String: Any]] else {
            return WindowDragMergeSnapshot(entries: [])
        }

        let entries = rawWindows.enumerated().compactMap { index, rawWindow -> Entry? in
            guard let windowLayer = (rawWindow[kCGWindowLayer as String] as? NSNumber)?.intValue,
                  let windowID = (rawWindow[kCGWindowNumber as String] as? NSNumber)?.uint32Value,
                  includingWindowID == nil || windowID == includingWindowID,
                  let processIdentifier = (rawWindow[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value,
                  processIdentifier > 0,
                  processIdentifier != excludingProcessIdentifier,
                  let bounds = rawWindow[kCGWindowBounds as String] as? [String: Any],
                  let quartzFrame = CGRect(dictionaryRepresentation: bounds as CFDictionary),
                  quartzFrame.width > 0,
                  quartzFrame.height > 0
            else { return nil }

            let frame = WindowRecoveryService.appKitFrame(
                fromAccessibilityPosition: quartzFrame.origin,
                size: quartzFrame.size,
                geometries: geometries
            )
            return Entry(
                stackingIndex: index,
                windowID: windowID,
                processIdentifier: processIdentifier,
                frame: frame,
                windowTitle: rawWindow[kCGWindowName as String] as? String ?? "",
                windowLayer: windowLayer
            )
        }
        return WindowDragMergeSnapshot(entries: entries)
    }

    /// Returns only the first visible foreign window below the dragged source.
    /// Its content area deliberately blocks windows underneath; falling through
    /// would allow an invisible title bar to become a merge destination.
    nonisolated func titleBarEntry(
        at point: CGPoint,
        excludingWindowID: CGWindowID? = nil,
        titleBarHeight: CGFloat = 48
    ) -> Entry? {
        // Capture preserves CGWindowList's front-to-back order. Tests and any
        // alternate producers must provide entries in that same order.
        for entry in entries {
            if entry.windowID == excludingWindowID { continue }
            guard entry.frame.contains(point) else { continue }
            // Floating windows and popups block hidden title bars but cannot
            // become native drag or merge targets themselves.
            guard entry.windowLayer == 0 else { return nil }
            let distanceFromTop = entry.frame.maxY - point.y
            guard (0...titleBarHeight).contains(distanceFromTop) else { return nil }
            return entry
        }
        return nil
    }

    @MainActor
    func titleBarTarget(at point: CGPoint) -> WindowActionTarget? {
        guard let entry = titleBarEntry(at: point) else { return nil }
        return target(for: entry)
    }

    @MainActor
    func titleBarTarget(
        below source: WindowActionTarget,
        at point: CGPoint
    ) -> WindowActionTarget? {
        guard let entry = titleBarEntry(
            at: point,
            excludingWindowID: source.windowID
        ) else { return nil }
        return target(for: entry)
    }

    @MainActor
    func target(for entry: Entry) -> WindowActionTarget? {
        guard let application = NSRunningApplication(
            processIdentifier: entry.processIdentifier
        ),
              WindowTargetResolver.normalized(application.bundleIdentifier) !=
                WindowTargetResolver.normalized(Bundle.main.bundleIdentifier)
        else { return nil }

        let descriptor = WindowSwitcherProcessDescriptor(
            processIdentifier: entry.processIdentifier,
            bundleIdentifier: application.bundleIdentifier,
            launchDate: application.launchDate
        )
        return WindowActionTarget(
            windowID: entry.windowID,
            processIdentifier: entry.processIdentifier,
            bundleIdentifier: application.bundleIdentifier,
            processGeneration: WindowSwitcherProcessGenerationRegistry.shared.generation(
                for: descriptor
            ),
            frame: entry.frame,
            applicationName: application.localizedName ?? "",
            windowTitle: entry.windowTitle
        )
    }
}

/// Serializes and coalesces WindowServer inventory reads. A rapid sequence of
/// clicks can cancel queued requests before they contact the compositor; at
/// most one already-running read is allowed to finish.
final class WindowDragMergeSnapshotExecutor: @unchecked Sendable {
    private let queue = DispatchQueue(
        label: "de.vossmedien.DisplayPilot.window-drag-snapshot",
        qos: .userInitiated
    )
    private let lock = NSLock()
    private var generation: UInt64 = 0

    func capture(
        geometries: [WindowDragSnapScreenGeometry],
        excludingProcessIdentifier: pid_t,
        includingWindowID: CGWindowID? = nil
    ) async -> WindowDragMergeSnapshot? {
        let requestGeneration = nextGeneration()
        return await withCheckedContinuation { continuation in
            queue.async { [weak self] in
                guard let self, self.isCurrent(requestGeneration) else {
                    continuation.resume(returning: nil)
                    return
                }
                let snapshot = WindowDragMergeSnapshot.capture(
                    geometries: geometries,
                    excludingProcessIdentifier: excludingProcessIdentifier,
                    includingWindowID: includingWindowID
                )
                continuation.resume(
                    returning: self.isCurrent(requestGeneration) ? snapshot : nil
                )
            }
        }
    }

    func cancel() {
        lock.lock()
        generation &+= 1
        lock.unlock()
    }

    private func nextGeneration() -> UInt64 {
        lock.lock()
        generation &+= 1
        let value = generation
        lock.unlock()
        return value
    }

    private func isCurrent(_ value: UInt64) -> Bool {
        lock.lock()
        let result = generation == value
        lock.unlock()
        return result
    }
}
