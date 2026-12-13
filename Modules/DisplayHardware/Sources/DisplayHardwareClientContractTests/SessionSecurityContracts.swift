import DisplayHardwareClient
import DisplayHardwareIPC
import Foundation

private enum SessionSecurityContractFailure: Error {
    case failed(String)
}

private actor ImmediateSessionTransport: DisplayHardwareTransport {
    private(set) var count = 0

    func execute(_ request: DisplayHardwareRequest) async throws -> DisplayHardwareResponse {
        count += 1
        return DisplayHardwareResponse(requestID: request.id, status: 0)
    }
}

private actor CancellationAwareSessionTransport: DisplayHardwareTransport {
    private var started = false
    private var mayComplete = false

    func execute(_ request: DisplayHardwareRequest) async throws -> DisplayHardwareResponse {
        started = true
        while !mayComplete {
            try Task.checkCancellation()
            await Task.yield()
        }
        return DisplayHardwareResponse(requestID: request.id, status: 0)
    }

    func complete() { mayComplete = true }
    var hasStarted: Bool { started }
}

private func sessionRequest(
    operation: DisplayHardwareOperation = .setVCP,
    priority: DisplayHardwarePriority = .userInitiated,
    value: UInt16? = 1
) -> DisplayHardwareRequest {
    DisplayHardwareRequest(
        operation: operation,
        priority: priority,
        busIdentifier: "bus-a",
        vendorID: 1,
        productID: 2,
        serialNumber: 3,
        feature: 0x10,
        value: value
    )
}

private func sessionScheduler(
    transport: any DisplayHardwareTransport
) -> DisplayHardwareScheduler {
    DisplayHardwareScheduler(transport: transport)
}

private func waitForSessionTransport(
    _ predicate: @escaping @Sendable () async -> Bool
) async throws {
    for _ in 0..<10_000 {
        if await predicate() { return }
        await Task.yield()
    }
    throw SessionSecurityContractFailure.failed("timed out waiting for transport")
}

func testSynchronousSessionGateRejectsBeforeActorCleanup() async throws {
    let transport = ImmediateSessionTransport()
    let scheduler = sessionScheduler(transport: transport)
    scheduler.beginSessionSecuritySuspension()
    do {
        _ = try await scheduler.execute(sessionRequest())
        throw SessionSecurityContractFailure.failed("session gate accepted operation")
    } catch DisplayHardwareSchedulerError.suspended {
    }
    guard await transport.count == 0 else {
        throw SessionSecurityContractFailure.failed("session-gated request reached transport")
    }
    await scheduler.prepareSessionSecurityResume()
    do {
        _ = try await scheduler.execute(sessionRequest())
        throw SessionSecurityContractFailure.failed("prepared scheduler opened before activation")
    } catch DisplayHardwareSchedulerError.suspended {
    }
    scheduler.completeSessionSecurityResume()
    _ = try await scheduler.execute(sessionRequest())
}

func testSuspendPreservesInFlightSafetyRecovery() async throws {
    let transport = CancellationAwareSessionTransport()
    let scheduler = sessionScheduler(transport: transport)
    let recovery = Task {
        try await scheduler.execute(sessionRequest(
            operation: .probeVCPWrite,
            priority: .maintenance,
            value: 50
        ))
    }
    try await waitForSessionTransport { await transport.hasStarted }
    scheduler.beginSessionSecuritySuspension()
    await scheduler.suspend()
    await transport.complete()
    _ = try await recovery.value
    do {
        _ = try await scheduler.execute(sessionRequest())
        throw SessionSecurityContractFailure.failed("suspended scheduler accepted new user work")
    } catch DisplayHardwareSchedulerError.suspended {
    }
}
