import DisplayHardwareIPC
import Foundation

actor DisplayHardwareBusScheduler {
    private struct Pending {
        var request: DisplayHardwareRequest
        var continuation: CheckedContinuation<DisplayHardwareResponse, Error>
    }

    private let transport: any DisplayHardwareTransport
    private let clock: DisplayHardwareSchedulerClock
    private var pending: [Pending] = []
    private var pumpTask: Task<Void, Never>?
    private var operationInFlight = false
    private var inFlightIsRecovery = false
    private var suspended = false
    private var consecutiveFailures = 0
    private var quarantineUntil: UInt64?
    private var writeTimestamps: [UInt64] = []
    private var completedOperations = 0
    private var failedOperations = 0
    private var coalescedWrites = 0
    private var timeoutCount = 0
    private var quarantineCount = 0

    init(transport: any DisplayHardwareTransport, clock: DisplayHardwareSchedulerClock) {
        self.transport = transport
        self.clock = clock
    }

    var circuitState: DisplayHardwareCircuitState {
        guard let quarantineUntil else { return .closed }
        return clock.nowNanoseconds() < quarantineUntil ? .quarantined : .halfOpen
    }

    var metrics: DisplayHardwareSchedulerMetrics {
        DisplayHardwareSchedulerMetrics(
            completedOperations: completedOperations,
            failedOperations: failedOperations,
            coalescedWrites: coalescedWrites,
            timeoutCount: timeoutCount,
            quarantineCount: quarantineCount,
            queuedOperations: pending.count,
            isOperationInFlight: operationInFlight
        )
    }

    func submit(_ request: DisplayHardwareRequest) async throws -> DisplayHardwareResponse {
        guard !suspended || request.isRecoveryRestore else {
            throw DisplayHardwareSchedulerError.suspended
        }
        return try await withCheckedThrowingContinuation { continuation in
            if request.isWrite,
               let key = request.coalescingKey,
               let index = pending.firstIndex(where: { $0.request.coalescingKey == key }) {
                pending[index].continuation.resume(
                    throwing: DisplayHardwareSchedulerError.superseded
                )
                pending[index] = Pending(request: request, continuation: continuation)
                coalescedWrites += 1
            } else {
                pending.append(Pending(request: request, continuation: continuation))
            }
            startPumpIfNeeded()
        }
    }

    func suspend() {
        guard !suspended else { return }
        suspended = true
        if !operationInFlight, !inFlightIsRecovery {
            pumpTask?.cancel()
        }
        let waiting = pending.filter { !$0.request.isRecoveryRestore }
        pending.removeAll { !$0.request.isRecoveryRestore }
        for operation in waiting {
            resume(operation, throwing: DisplayHardwareSchedulerError.suspended)
        }
        startPumpIfNeeded()
    }

    func resume() {
        guard suspended else { return }
        suspended = false
        startPumpIfNeeded()
    }

    private func startPumpIfNeeded() {
        guard pumpTask == nil, hasRunnableOperation else { return }
        pumpTask = Task { await drain() }
    }

    private func drain() async {
        while !Task.isCancelled, let operation = popNextRunnable() {
            let now = clock.nowNanoseconds()
            if let quarantineUntil,
               now < quarantineUntil,
               !operation.request.isRecoveryRestore {
                failedOperations += 1
                resume(operation, throwing: DisplayHardwareSchedulerError.quarantined)
                continue
            }
            if quarantineUntil != nil {
                self.quarantineUntil = nil
            }

            do {
                inFlightIsRecovery = operation.request.isRecoveryRestore
                if operation.request.isWrite {
                    try await throttleWrites(cost: operation.request.writeCost)
                }
                operationInFlight = true
                let response = try await transport.execute(operation.request)
                record(response: response)
                resume(operation, returning: response)
            } catch {
                if Task.isCancelled,
                   suspended,
                   !operation.request.isRecoveryRestore {
                    resume(operation, throwing: DisplayHardwareSchedulerError.suspended)
                } else {
                    record(error: error)
                    resume(operation, throwing: error)
                }
            }
            operationInFlight = false
            inFlightIsRecovery = false
        }
        pumpTask = nil
        startPumpIfNeeded()
    }

    private var hasRunnableOperation: Bool {
        pending.contains { !suspended || $0.request.isRecoveryRestore }
    }

    private func popNextRunnable() -> Pending? {
        let runnable = pending.indices.filter {
            !suspended || pending[$0].request.isRecoveryRestore
        }
        guard !runnable.isEmpty else { return nil }
        let index = runnable.min { lhs, rhs in
            schedulingRank(pending[lhs].request) < schedulingRank(pending[rhs].request)
        } ?? runnable[0]
        return pending.remove(at: index)
    }

    private func schedulingRank(_ request: DisplayHardwareRequest) -> Int {
        if request.isRecoveryRestore { return -1 }
        if request.priority == .userInitiated, request.isWrite { return 0 }
        if request.isWrite { return 1 }
        if request.priority == .userInitiated, !request.isProbe { return 2 }
        if request.priority == .userInitiated { return 3 }
        if !request.isProbe { return 4 }
        return 5
    }

    private func throttleWrites(cost: Int) async throws {
        while true {
            let now = clock.nowNanoseconds()
            writeTimestamps.removeAll { now &- $0 >= 1_000_000_000 }
            guard writeTimestamps.count + cost > 10,
                  let oldest = writeTimestamps.first
            else {
                writeTimestamps.append(contentsOf: repeatElement(now, count: cost))
                return
            }
            let wait = 1_000_000_001 &- (now &- oldest)
            try await clock.sleep(wait)
        }
    }

    private func record(response: DisplayHardwareResponse) {
        if response.status == 0 {
            consecutiveFailures = 0
            quarantineUntil = nil
            completedOperations += 1
        } else {
            recordFailure()
        }
    }

    private func record(error: Error) {
        if error as? DisplayHardwareTransportError == .timedOut {
            timeoutCount += 1
            consecutiveFailures = max(consecutiveFailures, 2)
        }
        recordFailure()
    }

    private func recordFailure() {
        failedOperations += 1
        consecutiveFailures += 1
        guard consecutiveFailures >= 3 else { return }
        let exponent = min(consecutiveFailures - 3, 5)
        let delay = UInt64(1 << exponent) * 1_000_000_000
        quarantineUntil = clock.nowNanoseconds() &+ delay
        quarantineCount += 1
    }

    private func resume(_ operation: Pending, returning response: DisplayHardwareResponse) {
        operation.continuation.resume(returning: response)
    }

    private func resume(_ operation: Pending, throwing error: Error) {
        operation.continuation.resume(throwing: error)
    }
}
