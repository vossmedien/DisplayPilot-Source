import Darwin
import DisplayHardwareClient
import DisplayHardwareIPC
import Foundation

private enum DeadlineTestFailure: Error, CustomStringConvertible {
    case failed(String)

    var description: String {
        switch self {
        case .failed(let message): message
        }
    }
}

private final class HeartbeatCounter: @unchecked Sendable {
    private let lock = NSLock()
    private var storedTicks = 0

    func tick() {
        lock.withLock { storedTicks += 1 }
    }

    var ticks: Int {
        lock.withLock { storedTicks }
    }
}

private final class ProcessIDRecorder: @unchecked Sendable {
    private let lock = NSLock()
    private var storedProcessIDs: [Int32] = []

    func record(_ processID: Int32) {
        lock.withLock { storedProcessIDs.append(processID) }
    }

    var last: Int32? {
        lock.withLock { storedProcessIDs.last }
    }
}

private func require(_ condition: @autoclosure () -> Bool, _ message: String) throws {
    if !condition() {
        throw DeadlineTestFailure.failed(message)
    }
}

private func milliseconds(_ duration: Duration) -> Double {
    let components = duration.components
    return Double(components.seconds) * 1_000
        + Double(components.attoseconds) / 1_000_000_000_000_000
}

private func connection(to serviceName: String) -> NSXPCConnection {
    let connection = NSXPCConnection(serviceName: serviceName)
    connection.remoteObjectInterface = NSXPCInterface(
        with: DisplayHardwareXPCProtocol.self
    )
    connection.resume()
    return connection
}

private func healthPID(from connection: NSXPCConnection) async throws -> Int32 {
    try await withCheckedThrowingContinuation { continuation in
        guard let proxy = connection.remoteObjectProxyWithErrorHandler({ _ in
            continuation.resume(throwing: DeadlineTestFailure.failed("health proxy failed"))
        }) as? DisplayHardwareXPCProtocol else {
            continuation.resume(throwing: DeadlineTestFailure.failed("health proxy unavailable"))
            return
        }
        proxy.health { processID in
            continuation.resume(returning: processID)
        }
    }
}

private func processExited(_ processID: Int32) async -> Bool {
    for _ in 0..<100 {
        if Darwin.kill(processID, 0) == -1, errno == ESRCH {
            return true
        }
        try? await Task.sleep(for: .milliseconds(10))
    }
    return false
}

private func hangingRequest(bus: String = "deadline-test-bus") -> DisplayHardwareRequest {
    DisplayHardwareRequest(
        operation: .probeDisplay,
        priority: .userInitiated,
        busIdentifier: bus,
        vendorID: 1,
        productID: 2,
        serialNumber: 3
    )
}

@main
@MainActor
private struct DisplayHardwareXPCHardDeadlineTestRunner {
    static func main() async {
        do {
            try await run()
            print("Display hardware XPC hard-deadline tests passed.")
        } catch {
            fputs("FAIL hardware XPC deadline: \(error)\n", stderr)
            exit(EXIT_FAILURE)
        }
    }

    private static func run() async throws {
        let serviceName = "de.vossmedien.DisplayPilot.HardwareHangTest"
        let healthConnection = connection(to: serviceName)
        let originalPID: Int32
        do {
            originalPID = try await healthPID(from: healthConnection)
        } catch {
            throw DeadlineTestFailure.failed("initial worker health failed: \(error)")
        }
        try require(originalPID > 1, "worker PID is invalid")
        healthConnection.invalidate()

        let heartbeat = HeartbeatCounter()
        let heartbeatTimer = DispatchSource.makeTimerSource(flags: .strict, queue: .main)
        heartbeatTimer.schedule(
            deadline: .now(),
            repeating: .milliseconds(20),
            leeway: .milliseconds(1)
        )
        heartbeatTimer.setEventHandler { heartbeat.tick() }
        heartbeatTimer.resume()
        let terminatedWorker = ProcessIDRecorder()
        let transport = DisplayHardwareXPCTransport(
            serviceName: serviceName,
            onWorkerTermination: { terminatedWorker.record($0) }
        )
        let clock = ContinuousClock()
        let started = clock.now
        do {
            _ = try await transport.execute(hangingRequest())
            throw DeadlineTestFailure.failed("intentional hang unexpectedly replied")
        } catch DisplayHardwareTransportError.timedOut {
        }
        let elapsed = milliseconds(started.duration(to: clock.now))
        heartbeatTimer.cancel()

        try require(elapsed >= 1_900, "deadline fired too early at \(elapsed) ms")
        try require(elapsed <= 2_200, "deadline exceeded 2.2 s at \(elapsed) ms")
        try require(heartbeat.ticks >= 50, "MainActor heartbeat stalled at \(heartbeat.ticks)")
        let timedOutPID = terminatedWorker.last
        try require(timedOutPID != nil, "transport did not identify timed-out worker")
        let didExit = await processExited(timedOutPID ?? 0)
        try require(didExit, "timed-out worker process survived")

        let recovery = DisplayHardwareRequest(
            operation: .getNativeBrightness,
            priority: .userInitiated,
            busIdentifier: "recovery-bus",
            displayID: 0
        )
        let recovered: DisplayHardwareResponse
        do {
            recovered = try await transport.execute(recovery)
        } catch {
            throw DeadlineTestFailure.failed("replacement worker request failed: \(error)")
        }
        try require(recovered.status == -1007, "replacement worker did not answer")

        let scheduler = DisplayHardwareScheduler(transport: transport)
        do {
            _ = try await scheduler.execute(hangingRequest(bus: "quarantine-bus"))
            throw DeadlineTestFailure.failed("scheduled hang unexpectedly replied")
        } catch DisplayHardwareTransportError.timedOut {
        } catch {
            throw DeadlineTestFailure.failed("scheduled hanging request failed unexpectedly: \(error)")
        }
        let quarantineStart = clock.now
        do {
            _ = try await scheduler.execute(recoveryForQuarantinedBus())
            throw DeadlineTestFailure.failed("second quarantined operation reached worker")
        } catch DisplayHardwareSchedulerError.quarantined {
        }
        let quarantineElapsed = milliseconds(quarantineStart.duration(to: clock.now))
        try require(quarantineElapsed <= 100, "quarantine rejection took \(quarantineElapsed) ms")
    }

    private static func recoveryForQuarantinedBus() -> DisplayHardwareRequest {
        DisplayHardwareRequest(
            operation: .getNativeBrightness,
            priority: .userInitiated,
            busIdentifier: "quarantine-bus",
            displayID: 0
        )
    }
}
