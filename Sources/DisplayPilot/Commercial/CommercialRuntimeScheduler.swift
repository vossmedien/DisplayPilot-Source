import Foundation
import Network

enum CommercialRuntimeEvent: Equatable, Sendable {
    case deadline
    case periodicRefresh
    case networkRestored
    case wake
    case systemClockChanged
}

struct CommercialSchedulePolicy: Sendable {
    static let minimumPeriodicInterval: TimeInterval = 15 * 60
    static let maximumPeriodicInterval: TimeInterval = 24 * 60 * 60

    static func boundedPeriodicInterval(_ requested: TimeInterval) -> TimeInterval {
        min(max(requested, minimumPeriodicInterval), maximumPeriodicInterval)
    }

    static func nextDeadline(for snapshot: CommercialAccessSnapshot, now: Date) -> Date? {
        guard let claims = snapshot.claims else { return nil }
        let value: String?
        switch snapshot.state {
        case .trialActive:
            value = claims.expiresAt
        case .licensed:
            value = claims.tokenExpiresAt
        case .grace:
            value = claims.graceUntil
        default:
            value = nil
        }
        guard let value, let date = parseDate(value) else { return nil }
        return max(date, now)
    }

    static func allowsAutomaticRefresh(
        now: Date,
        lastAttempt: Date?,
        minimumInterval: TimeInterval
    ) -> Bool {
        guard let lastAttempt else { return true }
        let elapsed = now.timeIntervalSince(lastAttempt)
        return elapsed < 0 || elapsed >= max(60, minimumInterval)
    }

    private static func parseDate(_ value: String) -> Date? {
        let fractional = ISO8601DateFormatter()
        fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return fractional.date(from: value) ?? ISO8601DateFormatter().date(from: value)
    }
}

@MainActor
final class CommercialRuntimeScheduler {
    typealias EventHandler = @MainActor @Sendable (CommercialRuntimeEvent) -> Void

    private let periodicInterval: TimeInterval
    private let monitorsNetwork: Bool
    private let eventHandler: EventHandler
    private var networkMonitor: NWPathMonitor?
    private let networkQueue = DispatchQueue(label: "de.vossmedien.DisplayPilot.commercial-network")
    private var deadlineTask: Task<Void, Never>?
    private var periodicTask: Task<Void, Never>?
    private(set) var isStarted = false

    init(
        periodicInterval: TimeInterval = ProductPolicy.current.periodicRefreshInterval,
        monitorsNetwork: Bool = true,
        eventHandler: @escaping EventHandler
    ) {
        self.periodicInterval = CommercialSchedulePolicy.boundedPeriodicInterval(periodicInterval)
        self.monitorsNetwork = monitorsNetwork
        self.eventHandler = eventHandler
    }

    func start() {
        guard !isStarted else { return }
        isStarted = true
        if monitorsNetwork {
            let monitor = NWPathMonitor()
            networkMonitor = monitor
            monitor.pathUpdateHandler = { [weak self] path in
                guard path.status == .satisfied else { return }
                Task { @MainActor [weak self] in
                    self?.eventHandler(.networkRestored)
                }
            }
            monitor.start(queue: networkQueue)
        }
        periodicTask = Task { [weak self] in
            guard let self else { return }
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(periodicInterval))
                guard !Task.isCancelled else { return }
                eventHandler(.periodicRefresh)
            }
        }
    }

    func scheduleDeadline(_ deadline: Date?, now: Date) {
        deadlineTask?.cancel()
        deadlineTask = nil
        guard isStarted, let deadline else { return }
        let delay = max(0, deadline.timeIntervalSince(now))
        deadlineTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(delay))
            guard !Task.isCancelled else { return }
            self?.eventHandler(.deadline)
        }
    }

    func stop() {
        guard isStarted else { return }
        isStarted = false
        deadlineTask?.cancel()
        periodicTask?.cancel()
        deadlineTask = nil
        periodicTask = nil
        networkMonitor?.cancel()
        networkMonitor?.pathUpdateHandler = nil
        networkMonitor = nil
    }
}
