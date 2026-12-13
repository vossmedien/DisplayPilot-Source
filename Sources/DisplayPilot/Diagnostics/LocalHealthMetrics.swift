import Foundation

enum LocalHealthMetric: String, CaseIterable, Sendable {
    case automationCommandFailures = "automation.command.failures"
    case diagnosticReportsGenerated = "diagnostics.reports.generated"
    case finderPassthroughReplays = "finder.passthrough.replays"
    case sessionCleanupTimeouts = "session.cleanup.timeouts"
    case sessionResumptions = "session.resumptions"
    case sessionSuspensions = "session.suspensions"
    case switcherCachedVisibleOverBudget = "switcher.cached-visible.over-budget"
    case switcherCachedVisibleWithinBudget = "switcher.cached-visible.within-budget"
    case switcherCacheEvictions = "switcher.cache.evictions"
    case switcherCacheHits = "switcher.cache.hits"
    case switcherCacheMisses = "switcher.cache.misses"
    case switcherCachePurges = "switcher.cache.purges"
    case switcherCaptureAttempts = "switcher.capture.attempts"
    case switcherCaptureCancellations = "switcher.capture.cancellations"
    case switcherCaptureCompletions = "switcher.capture.completions"
    case switcherColdVisibleOverBudget = "switcher.cold-visible.over-budget"
    case switcherColdVisibleWithinBudget = "switcher.cold-visible.within-budget"
}

struct LocalHealthMetricsSnapshot: Equatable, Sendable {
    let counters: [LocalHealthMetric: UInt64]
    var inputEvents: InputEventDiagnosticsSnapshot? = nil
}

protocol LocalHealthMetricsRecording: Sendable {
    func increment(_ metric: LocalHealthMetric, by amount: UInt64)
    func snapshot() -> LocalHealthMetricsSnapshot
}

extension LocalHealthMetricsRecording {
    func increment(_ metric: LocalHealthMetric) {
        increment(metric, by: 1)
    }
}

final class LocalHealthMetricsStore: LocalHealthMetricsRecording, @unchecked Sendable {
    static let shared = LocalHealthMetricsStore()
    let inputEvents = InputEventDiagnostics()

    private let lock = NSLock()
    private var counters: [LocalHealthMetric: UInt64] = [:]

    func increment(_ metric: LocalHealthMetric, by amount: UInt64) {
        guard amount > 0 else { return }
        lock.withLock {
            let current = counters[metric, default: 0]
            let addition = current.addingReportingOverflow(amount)
            counters[metric] = addition.overflow ? .max : addition.partialValue
        }
    }

    func snapshot() -> LocalHealthMetricsSnapshot {
        let recordedCounters = lock.withLock { counters }
        return LocalHealthMetricsSnapshot(counters: recordedCounters, inputEvents: inputEvents.snapshot())
    }
}
