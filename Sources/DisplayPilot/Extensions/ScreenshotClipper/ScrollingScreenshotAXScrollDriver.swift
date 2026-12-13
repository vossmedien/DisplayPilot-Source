import ApplicationServices
import CoreGraphics
import Foundation

enum ScrollingScreenshotScrollOutcome: Equatable, Sendable {
    case advanced
    case atEnd
    case failed(Int32)
    case cancelled

    static func axFailure(_ error: AXError) -> Self {
        .failed(Int32(error.rawValue))
    }
}

struct ScrollingScreenshotScrollOperation: @unchecked Sendable {
    let perform: () -> ScrollingScreenshotScrollOutcome
}

actor ScrollingScreenshotAXScrollDriver {
    typealias OperationResolver = @Sendable (pid_t) -> [ScrollingScreenshotScrollOperation]
    typealias Sleeper = @Sendable (Int) async throws -> Void
    typealias CancellationCheck = @Sendable () -> Bool

    private let resolveOperations: OperationResolver
    private let sleep: Sleeper
    private var workerIsBusy = false
    private var workerWaiters: [CheckedContinuation<Void, Never>] = []

    init() {
        resolveOperations = ScrollingScreenshotAXSystemResolver.operations
        sleep = { milliseconds in
            try await Task.sleep(for: .milliseconds(milliseconds))
        }
    }

    init(
        resolveOperations: @escaping OperationResolver,
        sleep: @escaping Sleeper
    ) {
        self.resolveOperations = resolveOperations
        self.sleep = sleep
    }

    func hasScrollTarget(processIdentifier: pid_t) async -> Bool {
        await acquireWorker()
        defer { releaseWorker() }
        guard !Task.isCancelled else { return false }
        return !resolveOperations(processIdentifier).isEmpty
    }

    func scrollDown(
        processIdentifier: pid_t,
        isCancelled: @escaping CancellationCheck = { false }
    ) async -> ScrollingScreenshotScrollOutcome {
        await acquireWorker()
        defer { releaseWorker() }
        guard !isCancelledNow(isCancelled) else { return .cancelled }

        for attempt in 0..<3 {
            guard !isCancelledNow(isCancelled) else { return .cancelled }
            let operations = resolveOperations(processIdentifier)
            guard !operations.isEmpty else { return .axFailure(.actionUnsupported) }
            var retryableFailure: ScrollingScreenshotScrollOutcome?
            var unsupportedFailure = ScrollingScreenshotScrollOutcome.axFailure(.actionUnsupported)
            var reachedEnd = false

            operationLoop: for operation in operations {
                guard !isCancelledNow(isCancelled) else { return .cancelled }
                let outcome = operation.perform()
                guard !isCancelledNow(isCancelled) else { return .cancelled }
                switch outcome {
                case .advanced, .cancelled:
                    return outcome
                case .atEnd:
                    // A focused inner scroller can be at its end while an outer
                    // scroll area in this freshly resolved chain can still move.
                    // Keep looking for a successful fallback; only report the end
                    // after every operation in this resolution has declined it,
                    // unless a retryable AX failure requires a fresh resolution.
                    reachedEnd = true
                case .failed(let code) where Self.isRetryable(code):
                    retryableFailure = outcome
                    if attempt < 2 { break operationLoop }
                case .failed(let code) where Self.isUnsupported(code):
                    unsupportedFailure = outcome
                case .failed:
                    return outcome
                }
            }

            if let retryableFailure {
                guard attempt < 2 else { return retryableFailure }
                guard !isCancelledNow(isCancelled) else { return .cancelled }
                do {
                    try await sleep(80)
                } catch {
                    return .cancelled
                }
                continue
            }
            if reachedEnd { return .atEnd }
            return unsupportedFailure
        }
        return .axFailure(.cannotComplete)
    }

    nonisolated static func normalizedPageStep(
        viewportHeight: CGFloat,
        contentHeight: CGFloat,
        overlapFraction: CGFloat = 0.18
    ) -> Double? {
        guard viewportHeight.isFinite,
              contentHeight.isFinite,
              overlapFraction.isFinite,
              overlapFraction >= 0,
              overlapFraction < 1,
              viewportHeight > 0,
              contentHeight > viewportHeight
        else { return nil }
        let scrollableHeight = contentHeight - viewportHeight
        let step = viewportHeight * (1 - overlapFraction) / scrollableHeight
        guard step.isFinite, step > 0 else { return nil }
        return min(Double(step), 1)
    }

    nonisolated static func nextScrollValue(
        current: Double,
        normalizedStep: Double,
        minimum: Double,
        maximum: Double
    ) -> Double? {
        guard current.isFinite,
              normalizedStep.isFinite,
              minimum.isFinite,
              maximum.isFinite,
              normalizedStep > 0,
              maximum > minimum
        else { return nil }
        let boundedCurrent = min(maximum, max(minimum, current))
        return min(maximum, boundedCurrent + normalizedStep * (maximum - minimum))
    }

    private func acquireWorker() async {
        guard workerIsBusy else {
            workerIsBusy = true
            return
        }
        await withCheckedContinuation { workerWaiters.append($0) }
    }

    private func releaseWorker() {
        guard !workerWaiters.isEmpty else {
            workerIsBusy = false
            return
        }
        workerWaiters.removeFirst().resume()
    }

    private func isCancelledNow(_ check: CancellationCheck) -> Bool {
        Task.isCancelled || check()
    }

    private nonisolated static func isRetryable(_ code: Int32) -> Bool {
        code == Int32(AXError.cannotComplete.rawValue) ||
            code == Int32(AXError.invalidUIElement.rawValue)
    }

    private nonisolated static func isUnsupported(_ code: Int32) -> Bool {
        code == Int32(AXError.attributeUnsupported.rawValue) ||
            code == Int32(AXError.actionUnsupported.rawValue)
    }
}
