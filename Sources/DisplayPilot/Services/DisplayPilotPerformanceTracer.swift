import Foundation
import OSLog

struct DisplayPilotPerformanceInterval: @unchecked Sendable {
    let name: StaticString
    let state: OSSignpostIntervalState
    let startedAt: UInt64
    let budgetMilliseconds: Double
    let mainQueueTurn: DisplayPilotMainQueueTurn
}

/// Set by a block queued on the main queue when the interval starts. It can only
/// run before the end if the interval gave up the main thread, that is, awaited.
final class DisplayPilotMainQueueTurn: @unchecked Sendable {
    private let lock = NSLock()
    private var didRun = false

    var hasRun: Bool { lock.withLock { didRun } }

    static func queued() -> DisplayPilotMainQueueTurn {
        let turn = DisplayPilotMainQueueTurn()
        DispatchQueue.main.async { turn.lock.withLock { turn.didRun = true } }
        return turn
    }
}

enum DisplayPilotPerformanceTracer {
    private static let logger = Logger(
        subsystem: DisplayPilotLog.subsystem,
        category: "PerformanceSignposts"
    )
    private static let signposter = OSSignposter(logger: logger)
    private static let switcherLock = NSLock()
    nonisolated(unsafe) private static var switcherPresentation: DisplayPilotPerformanceInterval?

    static func begin(
        _ name: StaticString,
        budgetMilliseconds: Double
    ) -> DisplayPilotPerformanceInterval {
        DisplayPilotPerformanceInterval(
            name: name,
            state: signposter.beginInterval(name),
            startedAt: DisplayPerformanceTimer.now(),
            budgetMilliseconds: budgetMilliseconds,
            mainQueueTurn: .queued()
        )
    }

    /// Only synchronous work blocks the main actor; awaited time does not.
    static func isMainActorSlowPath(_ interval: DisplayPilotPerformanceInterval, elapsed: Double) -> Bool {
        Thread.isMainThread && elapsed > 100 && !interval.mainQueueTurn.hasRun
    }

    static func end(_ interval: DisplayPilotPerformanceInterval) {
        signposter.endInterval(interval.name, interval.state)
        let elapsed = DisplayPerformanceTimer.elapsedMilliseconds(since: interval.startedAt)
        if elapsed > interval.budgetMilliseconds {
            logger.warning(
                "Performance budget exceeded for \(String(describing: interval.name), privacy: .public): \(elapsed, privacy: .public) ms > \(interval.budgetMilliseconds, privacy: .public) ms"
            )
        }
        if isMainActorSlowPath(interval, elapsed: elapsed) {
            logger.warning(
                "MainActor slow path for \(String(describing: interval.name), privacy: .public): \(elapsed, privacy: .public) ms"
            )
        }
    }

    static func event(_ name: StaticString) {
        signposter.emitEvent(name)
    }

    static func recordClipboardScrollFrame(milliseconds: Double) {
        guard milliseconds > 50 else { return }
        signposter.emitEvent("Clipboard-Scroll-Hitch")
        logger.warning(
            "Clipboard shelf scroll hitch: \(milliseconds, privacy: .public) ms"
        )
    }

    static func finishClipboardScrollSession(samples: [Double]) {
        guard let p95 = percentile95(samples) else { return }
        signposter.emitEvent("Clipboard-Scroll-Finished")
        logger.notice(
            "Clipboard shelf scroll completed samples=\(samples.count, privacy: .public) p95=\(p95, privacy: .public) ms max=\((samples.max() ?? p95), privacy: .public) ms"
        )
        if p95 > (1_000 / 60) {
            logger.warning(
                "Clipboard shelf scroll p95 exceeded 60 Hz budget: \(p95, privacy: .public) ms"
            )
        }
    }

    static func percentile95(_ samples: [Double]) -> Double? {
        guard !samples.isEmpty else { return nil }
        let ordered = samples.sorted()
        let index = min(Int(ceil(Double(ordered.count) * 0.95)) - 1, ordered.count - 1)
        return ordered[max(index, 0)]
    }

    static func beginWindowSwitcherPresentation() {
        switcherLock.withLock {
            guard switcherPresentation == nil else { return }
            switcherPresentation = begin("Window-Switcher", budgetMilliseconds: 150)
        }
    }

    static var hasActiveWindowSwitcherPresentation: Bool {
        switcherLock.withLock { switcherPresentation != nil }
    }

    static func endWindowSwitcherPresentation() {
        let interval = switcherLock.withLock { () -> DisplayPilotPerformanceInterval? in
            defer { switcherPresentation = nil }
            return switcherPresentation
        }
        interval.map(end)
    }
}
