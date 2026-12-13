import Foundation

enum DisplayHardwareWorkerConnectionRole: Equatable {
    case normal
    case recoveryLeader
}

final class DisplayHardwareWorkerRestartGate: @unchecked Sendable {
    static let shared = DisplayHardwareWorkerRestartGate()

    private enum Phase {
        case quiet(untilNanoseconds: UInt64)
        case recovering
    }

    private enum AcquisitionDecision {
        case acquired(DisplayHardwareWorkerConnectionRole)
        case wait(UInt64)
    }

    private static let quietPeriodNanoseconds: UInt64 = 350_000_000
    private static let followerPollNanoseconds: UInt64 = 20_000_000
    private let lock = NSLock()
    private var phaseByService: [String: Phase] = [:]

    func markWorkerTerminated(serviceName: String) {
        let now = DispatchTime.now().uptimeNanoseconds
        let addition = now.addingReportingOverflow(Self.quietPeriodNanoseconds)
        let deadline = addition.overflow ? UInt64.max : addition.partialValue
        lock.withLock {
            phaseByService[serviceName] = .quiet(untilNanoseconds: deadline)
        }
    }

    func acquireConnectionRole(
        serviceName: String
    ) async throws -> DisplayHardwareWorkerConnectionRole {
        while true {
            let decision = lock.withLock { acquisitionDecision(serviceName: serviceName) }
            switch decision {
            case .acquired(let role):
                return role
            case .wait(let nanoseconds):
                try await Task.sleep(nanoseconds: nanoseconds)
            }
        }
    }

    func completeRecovery(serviceName: String) {
        lock.withLock {
            guard case .recovering = phaseByService[serviceName] else { return }
            phaseByService.removeValue(forKey: serviceName)
        }
    }

    func recoveryFailed(serviceName: String) {
        lock.withLock {
            guard case .recovering = phaseByService[serviceName] else { return }
            phaseByService.removeValue(forKey: serviceName)
        }
    }

    private func acquisitionDecision(serviceName: String) -> AcquisitionDecision {
        guard let phase = phaseByService[serviceName] else {
            return .acquired(.normal)
        }
        switch phase {
        case .recovering:
            return .wait(Self.followerPollNanoseconds)
        case .quiet(let untilNanoseconds):
            let now = DispatchTime.now().uptimeNanoseconds
            guard now >= untilNanoseconds else {
                return .wait(untilNanoseconds - now)
            }
            phaseByService[serviceName] = .recovering
            return .acquired(.recoveryLeader)
        }
    }
}
