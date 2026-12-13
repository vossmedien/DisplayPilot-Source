import Dispatch
import Foundation

enum DisplayPerformanceTimer {
    static func now() -> UInt64 {
        DispatchTime.now().uptimeNanoseconds
    }

    static func elapsedMilliseconds(since start: UInt64) -> Double {
        Double(now().saturatingSubtracting(start)) / 1_000_000
    }

    static func formattedElapsedMilliseconds(since start: UInt64) -> String {
        String(format: "%.1f", elapsedMilliseconds(since: start))
    }
}

@MainActor
final class DisplayRefreshCoordinator {
    private var task: Task<Void, Never>?

    func schedule(
        reason: String,
        delayNanoseconds: UInt64 = 250_000_000,
        operation: @escaping @MainActor () -> Void
    ) {
        task?.cancel()
        task = Task { @MainActor in
            if delayNanoseconds > 0 {
                try? await Task.sleep(nanoseconds: delayNanoseconds)
            }

            guard !Task.isCancelled else {
                return
            }

            DisplayPilotLog.performance.info("Display refresh running, reason: \(reason, privacy: .public)")
            operation()
        }
    }

    func cancel() {
        task?.cancel()
        task = nil
    }
}

actor HardwareCommandRateLimiter {
    static let shared = HardwareCommandRateLimiter()

    private var lastRunByKey: [String: UInt64] = [:]
    private let now: @Sendable () -> UInt64
    private let sleep: @Sendable (UInt64) async -> Void

    init(
        now: @escaping @Sendable () -> UInt64 = { DispatchTime.now().uptimeNanoseconds },
        sleep: @escaping @Sendable (UInt64) async -> Void = { nanoseconds in
            try? await Task.sleep(nanoseconds: nanoseconds)
        }
    ) {
        self.now = now
        self.sleep = sleep
    }

    func wait(
        for key: String,
        minimumIntervalNanoseconds: UInt64 = 180_000_000
    ) async {
        let current = now()
        if let lastRun = lastRunByKey[key], current >= lastRun {
            let elapsed = current - lastRun
            if elapsed < minimumIntervalNanoseconds {
                await sleep(minimumIntervalNanoseconds - elapsed)
            }
        }

        lastRunByKey[key] = now()
    }
}

private extension UInt64 {
    func saturatingSubtracting(_ value: UInt64) -> UInt64 {
        self >= value ? self - value : 0
    }
}
