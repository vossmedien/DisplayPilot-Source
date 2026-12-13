import DisplayHardwareIPC
import Foundation

public enum DisplayHardwareClientRuntime {
    public static let sharedScheduler = DisplayHardwareScheduler()
}

public enum DisplayHardwareSchedulerError: LocalizedError, Equatable {
    case quarantined
    case superseded
    case suspended

    public var errorDescription: String? {
        switch self {
        case .quarantined:
            "Der Hardwarebus wird nach wiederholten Fehlern vorübergehend geschützt."
        case .superseded:
            "Die Hardwareanfrage wurde durch einen neueren Wert ersetzt."
        case .suspended:
            "Hardwarezugriffe sind während der gesicherten Sitzungspause deaktiviert."
        }
    }
}

public enum DisplayHardwareCircuitState: Equatable, Sendable {
    case closed
    case quarantined
    case halfOpen
}

public struct DisplayHardwareSchedulerMetrics: Equatable, Sendable {
    public let completedOperations: Int
    public let failedOperations: Int
    public let coalescedWrites: Int
    public let timeoutCount: Int
    public let quarantineCount: Int
    public let queuedOperations: Int
    public let isOperationInFlight: Bool
}

public struct DisplayHardwareSchedulerClock: Sendable {
    let nowNanoseconds: @Sendable () -> UInt64
    let sleep: @Sendable (UInt64) async throws -> Void

    public init(
        nowNanoseconds: @escaping @Sendable () -> UInt64,
        sleep: @escaping @Sendable (UInt64) async throws -> Void
    ) {
        self.nowNanoseconds = nowNanoseconds
        self.sleep = sleep
    }

    public static func continuous() -> DisplayHardwareSchedulerClock {
        let clock = ContinuousClock()
        let origin = clock.now
        return DisplayHardwareSchedulerClock(
            nowNanoseconds: {
                let components = origin.duration(to: clock.now).components
                let seconds = UInt64(max(components.seconds, 0))
                let subsecond = UInt64(max(components.attoseconds, 0) / 1_000_000_000)
                return seconds.multipliedReportingOverflow(by: 1_000_000_000).partialValue
                    &+ subsecond
            },
            sleep: { nanoseconds in
                let capped = min(nanoseconds, UInt64(Int64.max))
                try await clock.sleep(for: .nanoseconds(Int64(capped)))
            }
        )
    }
}

public actor DisplayHardwareScheduler {
    private let transport: any DisplayHardwareTransport
    private let clock: DisplayHardwareSchedulerClock
    private nonisolated let sessionSecurityGate = DisplayHardwareSessionSecurityGate()
    private var buses: [String: DisplayHardwareBusScheduler] = [:]
    private var isSuspended = false

    public init(
        transport: any DisplayHardwareTransport = DisplayHardwareXPCTransport(),
        clock: DisplayHardwareSchedulerClock = .continuous()
    ) {
        self.transport = transport
        self.clock = clock
    }

    public func execute(_ request: DisplayHardwareRequest) async throws -> DisplayHardwareResponse {
        guard request.isRecoveryRestore || (!sessionSecurityGate.isSuspended && !isSuspended) else {
            throw DisplayHardwareSchedulerError.suspended
        }
        let scheduler = bus(for: request.busIdentifier)
        return try await scheduler.submit(request)
    }

    public nonisolated func beginSessionSecuritySuspension() {
        sessionSecurityGate.suspend()
    }

    public func suspend() async {
        sessionSecurityGate.suspend()
        guard !isSuspended else { return }
        isSuspended = true
        for scheduler in buses.values {
            await scheduler.suspend()
        }
    }

    public func resume() async {
        await prepareSessionSecurityResume()
        completeSessionSecurityResume()
    }

    public func prepareSessionSecurityResume() async {
        if isSuspended {
            isSuspended = false
            for scheduler in buses.values {
                await scheduler.resume()
            }
        }
    }

    public nonisolated func completeSessionSecurityResume() {
        sessionSecurityGate.resume()
    }

    public func circuitState(for busIdentifier: String) async -> DisplayHardwareCircuitState {
        guard let scheduler = buses[busIdentifier] else { return .closed }
        return await scheduler.circuitState
    }

    public func metrics(for busIdentifier: String) async -> DisplayHardwareSchedulerMetrics {
        let scheduler = bus(for: busIdentifier)
        return await scheduler.metrics
    }

    private func bus(for identifier: String) -> DisplayHardwareBusScheduler {
        if let existing = buses[identifier] {
            return existing
        }
        let scheduler = DisplayHardwareBusScheduler(transport: transport, clock: clock)
        buses[identifier] = scheduler
        return scheduler
    }
}
