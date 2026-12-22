import XCTest
@testable import SessionSecurity

@MainActor
final class SessionSecurityCoordinatorTests: XCTestCase {
    func testStateTruthTableUsesAwakeAndActiveFacts() {
        let cases: [(SessionSecurityFacts, SessionSecurityState)] = [
            (.init(isSystemAwake: true, isUserSessionActive: true), .active),
            (.init(isSystemAwake: true, isUserSessionActive: false), .locked),
            (.init(isSystemAwake: false, isUserSessionActive: true), .sleeping),
            (.init(isSystemAwake: false, isUserSessionActive: false), .sleeping)
        ]
        for (facts, expected) in cases {
            XCTAssertEqual(facts.state, expected)
            XCTAssertEqual(SessionSecurityCoordinator(facts: facts).state, expected)
        }
    }

    func testDuplicateEventsDoNotRepeatBarrierOrResume() async {
        let spy = ParticipantSpy(identifier: "duplicate")
        let coordinator = SessionSecurityCoordinator()
        coordinator.register(spy.participant())

        coordinator.handle(.sessionDidLock)
        coordinator.handle(.sessionDidLock)
        XCTAssertEqual(spy.beginCount, 1)
        XCTAssertEqual(spy.purgeCount, 1)

        coordinator.handle(.sessionDidUnlock)
        coordinator.handle(.sessionDidUnlock)
        await settle()
        XCTAssertEqual(spy.resumeCount, 1)
    }

    func testWakeWhileLockedDoesNotResume() async {
        let spy = ParticipantSpy(identifier: "wake-locked")
        let coordinator = SessionSecurityCoordinator()
        coordinator.register(spy.participant())

        coordinator.handle(.sessionDidLock)
        coordinator.handle(.systemWillSleep)
        coordinator.handle(.systemDidWake)
        await settle()

        XCTAssertEqual(coordinator.state, .locked)
        XCTAssertFalse(coordinator.requireSensitiveAction())
        XCTAssertEqual(spy.resumeCount, 0)
    }

    func testUnlockWhileSleepingDoesNotResume() async {
        let spy = ParticipantSpy(identifier: "unlock-sleeping")
        let coordinator = SessionSecurityCoordinator()
        coordinator.register(spy.participant())

        coordinator.handle(.sessionDidLock)
        coordinator.handle(.systemWillSleep)
        coordinator.handle(.sessionDidUnlock)
        await settle()

        XCTAssertEqual(coordinator.state, .sleeping)
        XCTAssertFalse(coordinator.requireSensitiveAction())
        XCTAssertEqual(spy.resumeCount, 0)
    }

    func testBlockedParticipantComesBackOnceItsPermissionIsReportedAgain() async {
        let running = ParticipantSpy(identifier: "running")
        let blocked = ParticipantSpy(identifier: "blocked")
        let permission = MutableResumePermission(false)
        let coordinator = SessionSecurityCoordinator()
        coordinator.register(running.participant())
        coordinator.register(blocked.participant(canResume: { permission.isAllowed }))
        coordinator.handle(.sessionDidLock)
        coordinator.handle(.sessionDidUnlock)
        await settle()
        XCTAssertEqual(coordinator.blockedParticipantIdentifiers, ["blocked"])

        await coordinator.resumeUnblockedParticipants()
        await settle()
        XCTAssertEqual(running.resumeCount, 1, "A still missing permission must not disturb running features")
        XCTAssertEqual(blocked.resumeCount, 0)

        permission.isAllowed = true
        await coordinator.resumeUnblockedParticipants()
        await settle()
        XCTAssertEqual(blocked.resumeCount, 1)
        XCTAssertTrue(coordinator.blockedParticipantIdentifiers.isEmpty)
        XCTAssertTrue(coordinator.allowsSensitiveActions)
    }

    func testSuspendDuringPermissionRecheckDiscardsLateResume() async {
        let gate = AsyncBoolGate()
        let spy = ParticipantSpy(identifier: "recheck-race")
        let coordinator = SessionSecurityCoordinator()
        coordinator.register(spy.participant(canResume: { await gate.wait() }))

        coordinator.handle(.sessionDidLock)
        coordinator.handle(.sessionDidUnlock)
        await gate.waitUntilObserved()
        let generationBeforeSuspend = coordinator.transitionGeneration
        coordinator.handle(.systemWillSleep)
        await gate.resolve(true)
        await settle()

        XCTAssertGreaterThan(coordinator.transitionGeneration, generationBeforeSuspend)
        XCTAssertEqual(coordinator.state, .sleeping)
        XCTAssertEqual(spy.resumeCount, 0)
        XCTAssertFalse(coordinator.requireSensitiveAction())
    }

    func testLateResumeCompletionIsResuspendedByGenerationGuard() async {
        let gate = AsyncVoidGate()
        let spy = ParticipantSpy(identifier: "resume-race")
        let coordinator = SessionSecurityCoordinator()
        coordinator.register(spy.participant(resume: {
            spy.resumeStartedCount += 1
            await gate.wait()
            spy.resumeCount += 1
        }))

        coordinator.handle(.sessionDidLock)
        coordinator.handle(.sessionDidUnlock)
        await gate.waitUntilObserved()
        coordinator.handle(.systemWillSleep)
        await gate.resolve()
        await settle()

        XCTAssertEqual(spy.resumeStartedCount, 1)
        XCTAssertEqual(spy.resumeCount, 1)
        XCTAssertEqual(spy.activateCount, 0)
        XCTAssertGreaterThanOrEqual(spy.beginCount, 3)
        XCTAssertGreaterThanOrEqual(spy.purgeCount, 3)
        XCTAssertFalse(coordinator.requireSensitiveAction())
    }

    func testSuspendBarrierPurgesEveryParticipantWithinBudget() throws {
        let coordinator = SessionSecurityCoordinator()
        let spies = SessionSecurityParticipantID.allForTests.map(ParticipantSpy.init)
        spies.forEach { coordinator.register($0.participant()) }

        coordinator.handle(.sessionDidLock)

        XCTAssertTrue(spies.allSatisfy { $0.beginCount == 1 && $0.purgeCount == 1 })
        let duration = try XCTUnwrap(coordinator.lastSuspendBarrierDuration)
        XCTAssertLessThan(duration, SessionSecurityCoordinator.suspendBarrierBudget)
    }

    func testSensitiveActionGateClosesBeforeAsyncCleanup() async {
        let cleanupGate = AsyncVoidGate()
        let coordinator = SessionSecurityCoordinator()
        coordinator.register(SessionSecurityParticipant(
            identifier: "cleanup",
            beginSuspension: {},
            cleanup: { await cleanupGate.wait() },
            resume: {}
        ))
        XCTAssertTrue(coordinator.requireSensitiveAction())

        coordinator.handle(.sessionDidLock)

        XCTAssertFalse(coordinator.requireSensitiveAction())
        await cleanupGate.waitUntilObserved()
        await cleanupGate.resolve()
    }

    func testResumeWaitsForOutstandingCleanup() async {
        let cleanupGate = AsyncVoidGate()
        let spy = ParticipantSpy(identifier: "cleanup-order")
        let coordinator = SessionSecurityCoordinator()
        coordinator.register(SessionSecurityParticipant(
            identifier: spy.identifier,
            beginSuspension: { spy.beginCount += 1 },
            cleanup: {
                spy.cleanupCount += 1
                await cleanupGate.wait()
            },
            resume: { spy.resumeCount += 1 }
        ))

        coordinator.handle(.sessionDidLock)
        coordinator.handle(.sessionDidUnlock)
        await cleanupGate.waitUntilObserved()
        await settle()
        XCTAssertEqual(spy.resumeCount, 0)
        XCTAssertFalse(coordinator.requireSensitiveAction())

        await cleanupGate.resolve()
        await settle()
        XCTAssertEqual(spy.resumeCount, 1)
        XCTAssertTrue(coordinator.requireSensitiveAction())
    }

    func testEveryParticipantPreparesBeforeAnyParticipantActivates() async {
        var events: [String] = []
        let coordinator = SessionSecurityCoordinator()
        for identifier in ["first", "second", "third"] {
            coordinator.register(.init(
                identifier: identifier,
                beginSuspension: {},
                resume: { events.append("prepare:\(identifier)") },
                activate: { events.append("activate:\(identifier)") }
            ))
        }

        coordinator.handle(.sessionDidLock)
        coordinator.handle(.sessionDidUnlock)
        await settle()

        XCTAssertEqual(events, [
            "prepare:first", "prepare:second", "prepare:third",
            "activate:first", "activate:second", "activate:third"
        ])
        XCTAssertTrue(coordinator.requireSensitiveAction())
    }

    func testPermissionDeniedParticipantRemainsSuspended() async {
        let spy = ParticipantSpy(identifier: "permission-denied")
        let coordinator = SessionSecurityCoordinator()
        coordinator.register(spy.participant(canResume: { false }))

        coordinator.handle(.sessionDidLock)
        coordinator.handle(.sessionDidUnlock)
        await settle()

        XCTAssertEqual(coordinator.state, .active)
        XCTAssertEqual(spy.resumeCount, 0)
        XCTAssertEqual(spy.activateCount, 0)
        XCTAssertEqual(coordinator.blockedParticipantIdentifiers, Set([spy.identifier]))
    }

    func testBlockedParticipantResumesOnlyAfterExplicitRevalidation() async {
        let permission = MutableResumePermission(false)
        let spy = ParticipantSpy(identifier: "permission-recheck")
        let coordinator = SessionSecurityCoordinator()
        coordinator.register(spy.participant(canResume: { permission.isAllowed }))
        coordinator.handle(.sessionDidLock)
        coordinator.handle(.sessionDidUnlock)
        await settle()
        XCTAssertEqual(spy.resumeCount, 0)

        permission.isAllowed = true
        coordinator.revalidateBlockedParticipants()
        await settle()

        XCTAssertEqual(spy.resumeCount, 1)
        XCTAssertEqual(spy.activateCount, 1)
        XCTAssertTrue(coordinator.blockedParticipantIdentifiers.isEmpty)
    }

    func testTerminationIsTerminalAndNeverResumes() async {
        let spy = ParticipantSpy(identifier: "termination")
        let coordinator = SessionSecurityCoordinator()
        coordinator.register(spy.participant())

        coordinator.handle(.applicationWillTerminate)
        let generation = coordinator.transitionGeneration
        coordinator.handle(.systemDidWake)
        coordinator.handle(.sessionDidUnlock)
        await settle()

        XCTAssertEqual(coordinator.state, .terminating)
        XCTAssertEqual(coordinator.transitionGeneration, generation)
        XCTAssertEqual(spy.resumeCount, 0)
        XCTAssertFalse(coordinator.requireSensitiveAction())
    }

    func testRepeatedSuspendResumeCyclesRemainIdempotent() async {
        let spy = ParticipantSpy(identifier: "cycles")
        let coordinator = SessionSecurityCoordinator()
        coordinator.register(spy.participant())

        for _ in 0..<4 {
            coordinator.handle(.sessionDidLock)
            coordinator.handle(.sessionDidLock)
            coordinator.handle(.sessionDidUnlock)
            coordinator.handle(.sessionDidUnlock)
            await settle()
        }

        XCTAssertEqual(spy.beginCount, 4)
        XCTAssertEqual(spy.purgeCount, 4)
        XCTAssertEqual(spy.resumeCount, 4)
        XCTAssertEqual(spy.activateCount, 4)
        XCTAssertTrue(coordinator.requireSensitiveAction())
    }

    private func settle() async {
        for _ in 0..<12 { await Task.yield() }
    }
}

@MainActor
private final class ParticipantSpy {
    let identifier: String
    var beginCount = 0
    var purgeCount = 0
    var cleanupCount = 0
    var resumeStartedCount = 0
    var resumeCount = 0
    var activateCount = 0

    init(identifier: String) { self.identifier = identifier }

    func participant(
        canResume: @escaping @MainActor () async -> Bool = { true },
        resume: (@MainActor () async -> Void)? = nil
    ) -> SessionSecurityParticipant {
        SessionSecurityParticipant(
            identifier: identifier,
            beginSuspension: { [weak self] in self?.beginCount += 1 },
            purge: { [weak self] in self?.purgeCount += 1 },
            cleanup: { [weak self] in self?.cleanupCount += 1 },
            canResume: canResume,
            resume: resume ?? { [weak self] in self?.resumeCount += 1 },
            activate: { [weak self] in self?.activateCount += 1 }
        )
    }
}

@MainActor
private final class MutableResumePermission {
    var isAllowed: Bool
    init(_ isAllowed: Bool) { self.isAllowed = isAllowed }
}

private actor AsyncBoolGate {
    private var continuation: CheckedContinuation<Bool, Never>?
    private var observed = false

    func wait() async -> Bool {
        observed = true
        return await withCheckedContinuation { continuation = $0 }
    }

    func waitUntilObserved() async {
        while !observed { await Task.yield() }
    }

    func resolve(_ value: Bool) {
        continuation?.resume(returning: value)
        continuation = nil
    }
}

private actor AsyncVoidGate {
    private var continuation: CheckedContinuation<Void, Never>?
    private var observed = false

    func wait() async {
        observed = true
        await withCheckedContinuation { continuation = $0 }
    }

    func waitUntilObserved() async {
        while !observed { await Task.yield() }
    }

    func resolve() {
        continuation?.resume()
        continuation = nil
    }
}

private extension SessionSecurityParticipantID {
    static let allForTests = [
        clipboardRepository, clipboardCapture, clipboardSync, clipboardShelf,
        clipboardLibrary, clipboardExpansion, smartPaste, windowSwitcher,
        extensionRuntime, automation, workspaceAutopilot, inputAndNetwork, displayHardware,
        adaptiveDisplay, actionSurfaces, alwaysAwake, menuBarControl, clipboardHygiene
    ]
}
