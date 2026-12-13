import Foundation

struct WindowSwitcherPreviewTelemetrySnapshot: Equatable, Sendable {
    var hits: UInt64 = 0
    var misses: UInt64 = 0
    var captureAttempts: UInt64 = 0
    var captureCompletions: UInt64 = 0
    var cancellations: UInt64 = 0
    var evictions: UInt64 = 0
    var purges: UInt64 = 0
    var cachedVisibleSamples: UInt64 = 0
    var cachedVisibleLatencyMilliseconds: UInt64?
    var coldVisibleSamples: UInt64 = 0
    var coldVisibleLatencyMilliseconds: UInt64?
}

final class WindowSwitcherPreviewTelemetry: @unchecked Sendable {
    private let lock = NSLock()
    private let healthMetrics: any LocalHealthMetricsRecording
    private var storage = WindowSwitcherPreviewTelemetrySnapshot()

    init(healthMetrics: any LocalHealthMetricsRecording = LocalHealthMetricsStore.shared) {
        self.healthMetrics = healthMetrics
    }

    func recordLookup(hit: Bool) {
        healthMetrics.increment(hit ? .switcherCacheHits : .switcherCacheMisses)
        mutate {
            if hit { $0.hits &+= 1 } else { $0.misses &+= 1 }
        }
    }

    func recordCaptureAttempts(_ count: Int) {
        healthMetrics.increment(.switcherCaptureAttempts, by: UInt64(max(count, 0)))
        mutate { $0.captureAttempts &+= UInt64(max(count, 0)) }
    }

    func recordCaptureCompletions(_ count: Int) {
        healthMetrics.increment(.switcherCaptureCompletions, by: UInt64(max(count, 0)))
        mutate { $0.captureCompletions &+= UInt64(max(count, 0)) }
    }

    func recordCancellation() {
        healthMetrics.increment(.switcherCaptureCancellations)
        mutate { $0.cancellations &+= 1 }
    }

    func recordEviction() {
        healthMetrics.increment(.switcherCacheEvictions)
        mutate { $0.evictions &+= 1 }
    }

    func recordPurge() {
        healthMetrics.increment(.switcherCachePurges)
        mutate { $0.purges &+= 1 }
    }

    func recordVisibleLatency(
        _ milliseconds: UInt64,
        path: WindowSwitcherPreviewVisibilityPath
    ) {
        let metric: LocalHealthMetric = switch path {
        case .cached:
            milliseconds <= 80 ? .switcherCachedVisibleWithinBudget : .switcherCachedVisibleOverBudget
        case .cold:
            milliseconds <= 500 ? .switcherColdVisibleWithinBudget : .switcherColdVisibleOverBudget
        }
        healthMetrics.increment(metric)
        mutate {
            switch path {
            case .cached:
                $0.cachedVisibleSamples &+= 1
                $0.cachedVisibleLatencyMilliseconds = milliseconds
            case .cold:
                $0.coldVisibleSamples &+= 1
                $0.coldVisibleLatencyMilliseconds = milliseconds
            }
        }
    }

    func snapshot() -> WindowSwitcherPreviewTelemetrySnapshot {
        lock.lock()
        defer { lock.unlock() }
        return storage
    }

    private func mutate(
        _ operation: (inout WindowSwitcherPreviewTelemetrySnapshot) -> Void
    ) {
        lock.lock()
        operation(&storage)
        lock.unlock()
    }
}
