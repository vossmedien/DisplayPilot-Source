import DisplayHardwareClient
import DisplayHardwareIPC
import Foundation

private enum ContractTestFailure: Error, CustomStringConvertible {
    case failed(String)

    var description: String {
        switch self {
        case .failed(let message): message
        }
    }
}

private func require(_ condition: @autoclosure () -> Bool, _ message: String) throws {
    if !condition() {
        throw ContractTestFailure.failed(message)
    }
}

private func waitUntil(
    _ description: String,
    _ predicate: @escaping @Sendable () async -> Bool
) async throws {
    for _ in 0..<10_000 {
        if await predicate() {
            return
        }
        await Task.yield()
    }
    throw ContractTestFailure.failed("Timed out waiting for \(description)")
}

private func request(
    operation: DisplayHardwareOperation = .setVCP,
    priority: DisplayHardwarePriority = .userInitiated,
    bus: String = "bus-a",
    value: UInt16? = 1,
    coalescingKey: String? = nil
) -> DisplayHardwareRequest {
    DisplayHardwareRequest(
        operation: operation,
        priority: priority,
        busIdentifier: bus,
        vendorID: 1,
        productID: 2,
        serialNumber: 3,
        feature: 0x10,
        value: value,
        coalescingKey: coalescingKey
    )
}

private actor ControlledTransport: DisplayHardwareTransport {
    private struct Active {
        let request: DisplayHardwareRequest
        let continuation: CheckedContinuation<DisplayHardwareResponse, Error>
    }

    private var active: [Active] = []
    private var history: [DisplayHardwareRequest] = []

    func execute(_ request: DisplayHardwareRequest) async throws -> DisplayHardwareResponse {
        history.append(request)
        return try await withCheckedThrowingContinuation { continuation in
            active.append(Active(request: request, continuation: continuation))
        }
    }

    func completeFirst(status: Int32 = 0) {
        guard !active.isEmpty else { return }
        let operation = active.removeFirst()
        operation.continuation.resume(returning: DisplayHardwareResponse(
            requestID: operation.request.id,
            status: status
        ))
    }

    var activeCount: Int { active.count }
    var requests: [DisplayHardwareRequest] { history }
}

private actor SequenceTransport: DisplayHardwareTransport {
    private var outcomes: [Result<Int32, DisplayHardwareTransportError>]
    private(set) var count = 0

    init(_ outcomes: [Result<Int32, DisplayHardwareTransportError>]) {
        self.outcomes = outcomes
    }

    func execute(_ request: DisplayHardwareRequest) async throws -> DisplayHardwareResponse {
        count += 1
        let outcome = outcomes.isEmpty ? .success(0) : outcomes.removeFirst()
        let status = try outcome.get()
        return DisplayHardwareResponse(requestID: request.id, status: status)
    }
}

private final class ManualClock: @unchecked Sendable {
    private let lock = NSLock()
    private var current: UInt64 = 0
    private(set) var sleeps: [UInt64] = []

    func now() -> UInt64 {
        lock.withLock { current }
    }

    func sleep(_ nanoseconds: UInt64) {
        lock.withLock {
            sleeps.append(nanoseconds)
            current &+= nanoseconds
        }
    }

    func advance(_ nanoseconds: UInt64) {
        lock.withLock { current &+= nanoseconds }
    }

    var recordedSleeps: [UInt64] {
        lock.withLock { sleeps }
    }
}

private func scheduler(
    transport: any DisplayHardwareTransport,
    clock: ManualClock = ManualClock()
) -> DisplayHardwareScheduler {
    DisplayHardwareScheduler(
        transport: transport,
        clock: DisplayHardwareSchedulerClock(
            nowNanoseconds: { clock.now() },
            sleep: { clock.sleep($0) }
        )
    )
}

private func testSameBusSerializationAndLatestWins() async throws {
    let transport = ControlledTransport()
    let scheduler = scheduler(transport: transport)
    let first = Task {
        try await scheduler.execute(request(value: 1, coalescingKey: "brightness"))
    }
    try await waitUntil("first operation") { await transport.activeCount == 1 }

    let second = Task {
        try await scheduler.execute(request(value: 2, coalescingKey: "brightness"))
    }
    try await waitUntil("queued second operation") {
        await scheduler.metrics(for: "bus-a").queuedOperations == 1
    }
    let third = Task {
        try await scheduler.execute(request(value: 3, coalescingKey: "brightness"))
    }
    try await waitUntil("coalesced third operation") {
        await scheduler.metrics(for: "bus-a").coalescedWrites == 1
    }

    do {
        _ = try await second.value
        throw ContractTestFailure.failed("superseded write unexpectedly succeeded")
    } catch DisplayHardwareSchedulerError.superseded {
    }
    await transport.completeFirst()
    _ = try await first.value
    try await waitUntil("latest operation") { await transport.activeCount == 1 }
    let values = await transport.requests.compactMap(\.value)
    try require(values == [1, 3], "latest-wins values were \(values)")
    await transport.completeFirst()
    _ = try await third.value
}

private func testDifferentBusesCanRunConcurrently() async throws {
    let transport = ControlledTransport()
    let scheduler = scheduler(transport: transport)
    let first = Task { try await scheduler.execute(request(bus: "bus-a")) }
    let second = Task { try await scheduler.execute(request(bus: "bus-b")) }
    try await waitUntil("two buses") { await transport.activeCount == 2 }
    await transport.completeFirst()
    await transport.completeFirst()
    _ = try await first.value
    _ = try await second.value
}

private func testWritesAreLimitedToTenPerSecond() async throws {
    let transport = SequenceTransport([])
    let clock = ManualClock()
    let scheduler = scheduler(transport: transport, clock: clock)
    for value in 0..<11 {
        _ = try await scheduler.execute(request(value: UInt16(value)))
    }
    let transportCount = await transport.count
    try require(transportCount == 11, "not all writes reached transport")
    try require(
        clock.recordedSleeps == [1_000_000_001],
        "write limiter slept \(clock.recordedSleeps)"
    )
}

private func testAtomicProbeConsumesTwoWriteSlots() async throws {
    let transport = SequenceTransport([])
    let clock = ManualClock()
    let scheduler = scheduler(transport: transport, clock: clock)
    for value in 0..<9 {
        _ = try await scheduler.execute(request(value: UInt16(value)))
    }
    _ = try await scheduler.execute(request(
        operation: .probeVCPWrite,
        priority: .maintenance,
        value: 50
    ))
    try require(
        clock.recordedSleeps == [1_000_000_001],
        "atomic probe did not consume two write slots: \(clock.recordedSleeps)"
    )
}

private func testProbeRestorePolicyPreservesExternalChanges() throws {
    let policy = DisplayHardwareProbeRestorePolicy.self
    try require(
        policy.decision(
            readSucceeded: true,
            currentValue: 51,
            originalValue: 50,
            probeValue: 51
        ) == .restoreOriginal,
        "probe target was not scheduled for restore"
    )
    try require(
        policy.decision(
            readSucceeded: true,
            currentValue: 72,
            originalValue: 50,
            probeValue: 51
        ) == .preserveExternalValue,
        "external value would be overwritten"
    )
    try require(
        policy.decision(
            readSucceeded: false,
            currentValue: 0,
            originalValue: 50,
            probeValue: 51
        ) == .unverifiable,
        "failed read was treated as restorable"
    )
}

private func testWritePrecedesReadbackAfterBusyProbe() async throws {
    let transport = ControlledTransport()
    let scheduler = scheduler(transport: transport)
    let probe = Task {
        try await scheduler.execute(request(
            operation: .probeDisplay,
            priority: .maintenance,
            value: nil
        ))
    }
    try await waitUntil("probe") { await transport.activeCount == 1 }
    let read = Task {
        try await scheduler.execute(request(
            operation: .getVCP,
            priority: .userInitiated,
            value: nil
        ))
    }
    let write = Task {
        try await scheduler.execute(request(
            operation: .setVCP,
            priority: .maintenance,
            value: 20
        ))
    }
    try await waitUntil("write and read queued") {
        await scheduler.metrics(for: "bus-a").queuedOperations == 2
    }
    await transport.completeFirst()
    _ = try await probe.value
    try await waitUntil("write after probe") { await transport.requests.count == 2 }
    let operations = await transport.requests.map(\.operation)
    try require(operations[1] == .setVCP, "readback overtook pending write")
    await transport.completeFirst()
    _ = try await write.value
    try await waitUntil("read after write") { await transport.requests.count == 3 }
    await transport.completeFirst()
    _ = try await read.value
}

private func testAtomicProbeExcludesSameBusUserWrite() async throws {
    let transport = ControlledTransport()
    let scheduler = scheduler(transport: transport)
    let probe = Task {
        try await scheduler.execute(request(
            operation: .probeVCPWrite,
            priority: .maintenance,
            value: 50
        ))
    }
    try await waitUntil("atomic probe") { await transport.activeCount == 1 }
    let write = Task {
        try await scheduler.execute(request(value: 72, coalescingKey: "brightness"))
    }
    try await waitUntil("user write behind probe") {
        await scheduler.metrics(for: "bus-a").queuedOperations == 1
    }
    let operationsBeforeCompletion = await transport.requests.map(\.operation)
    try require(
        operationsBeforeCompletion == [.probeVCPWrite],
        "user write interleaved with atomic probe"
    )
    await transport.completeFirst()
    _ = try await probe.value
    try await waitUntil("user write after probe") { await transport.activeCount == 1 }
    let operations = await transport.requests.map(\.operation)
    try require(
        operations == [.probeVCPWrite, .setVCP],
        "atomic probe order was \(operations)"
    )
    await transport.completeFirst()
    _ = try await write.value
}

private func testConditionalRecoveryBypassesTimeoutQuarantine() async throws {
    let transport = SequenceTransport([.failure(.timedOut), .success(0)])
    let scheduler = scheduler(transport: transport)
    do {
        _ = try await scheduler.execute(request(
            operation: .probeVCPWrite,
            priority: .maintenance,
            value: 50
        ))
        throw ContractTestFailure.failed("probe timeout unexpectedly succeeded")
    } catch DisplayHardwareTransportError.timedOut {
    }
    _ = try await scheduler.execute(request(
        operation: .restoreVCPIfMatching,
        priority: .maintenance,
        value: 50
    ))
    let transportCount = await transport.count
    try require(transportCount == 2, "recovery restore never reached transport")
    let state = await scheduler.circuitState(for: "bus-a")
    try require(state == .closed, "successful recovery left bus in \(state)")
}

private func testTimeoutImmediatelyQuarantinesBus() async throws {
    let transport = SequenceTransport([.failure(.timedOut)])
    let scheduler = scheduler(transport: transport)
    do {
        _ = try await scheduler.execute(request())
        throw ContractTestFailure.failed("timeout unexpectedly succeeded")
    } catch DisplayHardwareTransportError.timedOut {
    }
    do {
        _ = try await scheduler.execute(request())
        throw ContractTestFailure.failed("quarantined request unexpectedly succeeded")
    } catch DisplayHardwareSchedulerError.quarantined {
    }
    let metrics = await scheduler.metrics(for: "bus-a")
    try require(metrics.timeoutCount == 1, "timeout metric was \(metrics.timeoutCount)")
    try require(metrics.quarantineCount == 1, "quarantine metric was \(metrics.quarantineCount)")
    let transportCount = await transport.count
    try require(transportCount == 1, "second request reached quarantined bus")
}

private func testSuspendIsIdempotentAndFailClosed() async throws {
    let transport = SequenceTransport([])
    let scheduler = scheduler(transport: transport)
    await scheduler.suspend()
    await scheduler.suspend()
    do {
        _ = try await scheduler.execute(request())
        throw ContractTestFailure.failed("suspended scheduler accepted operation")
    } catch DisplayHardwareSchedulerError.suspended {
    }
    await scheduler.resume()
    await scheduler.resume()
    _ = try await scheduler.execute(request())
}

private func testSafetyRecoveryRunsWhileSuspended() async throws {
    let transport = SequenceTransport([])
    let scheduler = scheduler(transport: transport)
    await scheduler.suspend()
    do {
        _ = try await scheduler.execute(request())
        throw ContractTestFailure.failed("suspended scheduler accepted a user write")
    } catch DisplayHardwareSchedulerError.suspended {
    }
    _ = try await scheduler.execute(request(
        operation: .restoreVCPIfMatching,
        priority: .maintenance,
        value: 50
    ))
    let transportCount = await transport.count
    try require(transportCount == 1, "safety recovery did not reach transport")
}

private func testQueuedRecoverySurvivesSuspend() async throws {
    let transport = ControlledTransport()
    let scheduler = scheduler(transport: transport)
    let active = Task { try await scheduler.execute(request()) }
    try await waitUntil("active user write") { await transport.activeCount == 1 }
    let recovery = Task {
        try await scheduler.execute(request(
            operation: .restoreVCPIfMatching,
            priority: .maintenance,
            value: 50
        ))
    }
    try await waitUntil("queued safety recovery") {
        await scheduler.metrics(for: "bus-a").queuedOperations == 1
    }
    await scheduler.suspend()
    let queuedAfterSuspend = await scheduler.metrics(for: "bus-a").queuedOperations
    try require(queuedAfterSuspend == 1, "suspend discarded queued safety recovery")
    await transport.completeFirst()
    _ = try await active.value
    try await waitUntil("recovery after suspend") { await transport.activeCount == 1 }
    await transport.completeFirst()
    _ = try await recovery.value
}

private func runContractTests() async {
    let tests: [(String, () async throws -> Void)] = [
            ("same-bus serialization and latest-wins", testSameBusSerializationAndLatestWins),
            ("different-bus concurrency", testDifferentBusesCanRunConcurrently),
            ("ten writes per second", testWritesAreLimitedToTenPerSecond),
            ("atomic probe write cost", testAtomicProbeConsumesTwoWriteSlots),
            ("probe restore preserves external changes", testProbeRestorePolicyPreservesExternalChanges),
            ("write before readback", testWritePrecedesReadbackAfterBusyProbe),
            ("atomic probe excludes user write", testAtomicProbeExcludesSameBusUserWrite),
            ("conditional recovery bypasses quarantine", testConditionalRecoveryBypassesTimeoutQuarantine),
            ("timeout quarantine", testTimeoutImmediatelyQuarantinesBus),
            ("idempotent suspend", testSuspendIsIdempotentAndFailClosed),
            ("safety recovery during suspend", testSafetyRecoveryRunsWhileSuspended),
            ("queued recovery survives suspend", testQueuedRecoverySurvivesSuspend),
            ("synchronous session gate", testSynchronousSessionGateRejectsBeforeActorCleanup),
            ("in-flight safety recovery", testSuspendPreservesInFlightSafetyRecovery)
    ]
    var failures = 0
    for (name, test) in tests {
        do {
            try await test()
            print("PASS \(name)")
        } catch {
            failures += 1
            fputs("FAIL \(name): \(error)\n", stderr)
        }
    }
    if failures > 0 {
        exit(EXIT_FAILURE)
    }
    print("DisplayHardwareClient contract tests passed.")
}

await runContractTests()
