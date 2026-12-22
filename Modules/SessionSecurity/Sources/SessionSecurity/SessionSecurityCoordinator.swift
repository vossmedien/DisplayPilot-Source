import Foundation

@MainActor
public final class SessionSecurityCoordinator {
    public static let suspendBarrierBudget: Duration = .milliseconds(250)

    public private(set) var facts: SessionSecurityFacts
    public private(set) var state: SessionSecurityState
    public private(set) var allowsSensitiveActions: Bool
    public private(set) var blockedParticipantIdentifiers: Set<String> = []
    public private(set) var lastSuspendBarrierDuration: Duration?
    public private(set) var transitionGeneration: UInt64 = 0

    public var onDidBecomeReady: (@MainActor (SessionSecurityActivationReason) -> Void)?

    private let clock: SessionSecurityClock
    private let cleanupTimeout: Duration
    private let metrics: SessionSecurityMetrics
    private var participants: [SessionSecurityParticipant] = []
    private var participantIdentifiers: Set<String> = []
    private var resumeTask: Task<Void, Never>?
    private var cleanupTasks: [UUID: Task<Void, Never>] = [:]
    private var pendingActivationReason: SessionSecurityActivationReason = .unlock
    private var isTerminating = false

    public init(
        facts: SessionSecurityFacts = .active,
        cleanupTimeout: Duration = .milliseconds(200),
        clock: SessionSecurityClock = .continuous,
        metrics: SessionSecurityMetrics = .disabled
    ) {
        self.facts = facts
        self.state = facts.state
        self.allowsSensitiveActions = facts.state == .active
        self.cleanupTimeout = cleanupTimeout
        self.clock = clock
        self.metrics = metrics
    }

    public func register(_ participant: SessionSecurityParticipant) {
        guard participantIdentifiers.insert(participant.identifier).inserted else { return }
        participants.append(participant)
        guard !allowsSensitiveActions else { return }
        participant.beginSuspension()
        participant.purge()
        startCleanup(for: participant)
    }

    @discardableResult
    public func handle(_ event: SessionSecurityEvent) -> SessionSecurityState {
        guard !isTerminating else { return .terminating }
        let previousFacts = facts
        let previousState = state
        apply(event)
        guard event == .applicationWillTerminate || facts != previousFacts else {
            return state
        }

        transitionGeneration &+= 1
        resumeTask?.cancel()
        resumeTask = nil
        allowsSensitiveActions = false

        if event == .applicationWillTerminate {
            isTerminating = true
            state = .terminating
            runSuspendBarrier()
            return state
        }

        state = facts.state
        if state == .active {
            pendingActivationReason = event == .systemDidWake ? .wake : .unlock
            startResume(generation: transitionGeneration)
        } else if previousState == .active {
            runSuspendBarrier()
        }
        return state
    }

    public func requireSensitiveAction() -> Bool {
        allowsSensitiveActions && state == .active && !isTerminating
    }

    public func revalidateBlockedParticipants() {
        guard state == .active,
              !isTerminating,
              resumeTask == nil,
              !blockedParticipantIdentifiers.isEmpty
        else { return }
        transitionGeneration &+= 1
        allowsSensitiveActions = false
        startResume(generation: transitionGeneration)
    }

    /// Asks only the blocked participants again and leaves everything running
    /// untouched while none of them can come back yet.
    public func resumeUnblockedParticipants() async {
        guard state == .active, !isTerminating, resumeTask == nil else { return }
        let generation = transitionGeneration
        for participant in participants
        where blockedParticipantIdentifiers.contains(participant.identifier) {
            let canResume = await participant.canResume()
            guard isCurrent(generation), resumeTask == nil else { return }
            if canResume {
                revalidateBlockedParticipants()
                return
            }
        }
    }

    private func apply(_ event: SessionSecurityEvent) {
        switch event {
        case .systemWillSleep:
            facts.isSystemAwake = false
        case .systemDidWake:
            facts.isSystemAwake = true
        case .sessionDidLock:
            facts.isUserSessionActive = false
        case .sessionDidUnlock:
            facts.isUserSessionActive = true
        case .applicationWillTerminate:
            break
        }
    }

    private func runSuspendBarrier() {
        let startedAt = clock.now()
        blockedParticipantIdentifiers.removeAll()
        for participant in participants {
            participant.beginSuspension()
            participant.purge()
        }
        lastSuspendBarrierDuration = startedAt.duration(to: clock.now())
        metrics.recordSuspension()
        participants.forEach { startCleanup(for: $0) }
    }

    private func startCleanup(for participant: SessionSecurityParticipant) {
        let identifier = UUID()
        let operation = Task { @MainActor [weak self] in
            await participant.cleanup()
            self?.cleanupTasks[identifier] = nil
        }
        cleanupTasks[identifier] = operation
        let timeoutClock = clock
        let timeout = cleanupTimeout
        Task { @MainActor [weak self, timeoutClock] in
            try? await timeoutClock.sleep(timeout)
            guard let operation = self?.cleanupTasks.removeValue(forKey: identifier) else { return }
            operation.cancel()
            self?.metrics.recordCleanupTimeout()
        }
    }

    private func startResume(generation: UInt64) {
        let reason = pendingActivationReason
        resumeTask = Task { @MainActor [weak self] in
            guard let self else { return }
            await awaitOutstandingCleanup(generation: generation)
            guard isCurrent(generation) else { return }
            var blocked: Set<String> = []
            var prepared: [SessionSecurityParticipant] = []
            for participant in participants {
                guard isCurrent(generation) else { return }
                guard await participant.canResume() else {
                    blocked.insert(participant.identifier)
                    continue
                }
                guard isCurrent(generation) else { return }
                await participant.resume()
                guard isCurrent(generation) else {
                    participant.beginSuspension()
                    participant.purge()
                    startCleanup(for: participant)
                    return
                }
                prepared.append(participant)
            }
            guard isCurrent(generation) else { return }
            blockedParticipantIdentifiers = blocked
            for participant in prepared {
                await participant.activate()
                guard isCurrent(generation) else { return }
            }
            allowsSensitiveActions = true
            metrics.recordResumption()
            resumeTask = nil
            onDidBecomeReady?(reason)
        }
    }

    private func awaitOutstandingCleanup(generation: UInt64) async {
        let operations = Array(cleanupTasks.values)
        for operation in operations {
            await operation.value
            guard isCurrent(generation) else { return }
        }
    }

    private func isCurrent(_ generation: UInt64) -> Bool {
        !Task.isCancelled &&
            transitionGeneration == generation &&
            state == .active &&
            !isTerminating
    }
}
