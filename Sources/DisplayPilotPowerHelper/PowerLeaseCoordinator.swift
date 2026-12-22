import DisplayPilotPowerIPC
import Foundation
import OSLog

/// All state, journal and pmset work is confined to this one worker queue.
final class PowerLeaseCoordinator: @unchecked Sendable {
    static let logger = Logger(subsystem: "de.vossmedien.DisplayPilot", category: "PowerHelper")
    let queue = DispatchQueue(label: "de.vossmedien.DisplayPilot.power.worker", qos: .utility)
    let backend = PowerSettingsBackend()
    var journal: PowerRecoveryJournal?
    var record: PowerRecoveryRecord?
    var active: ActivePowerLease?
    var lastFailure: PowerHelperFailure?
    var lowPowerAvailable = false
    var removal = PowerRemovalGate()
    var isInitialized = false
    private var watchdog: DispatchSourceTimer?

    func start() {
        queue.async { [self] in
            do {
                journal = try PowerRecoveryJournal()
                record = try journal?.read()
                isInitialized = true
                if record != nil { restore(reason: .appDisconnected) }
            } catch {
                lastFailure = (error as? PowerHelperFailure) ?? .journalUnavailable
            }
            let timer = DispatchSource.makeTimerSource(queue: queue)
            timer.schedule(deadline: .now() + 5, repeating: 5, leeway: .seconds(1))
            timer.setEventHandler { [weak self] in self?.tick() }
            watchdog = timer
            timer.resume()
        }
    }

    func perform(
        _ data: Data, owner: uid_t, connectionID: UUID,
        isConnected: @escaping @Sendable () -> Bool, reply: @escaping @Sendable (Data) -> Void
    ) {
        queue.async { [self] in
            do {
                guard isConnected(), data.count <= PowerHelperLimits.maximumMessageBytes,
                      let request = try? JSONDecoder().decode(PowerHelperRequest.self, from: data), request.version == 1
                else { throw PowerHelperFailure.invalidRequest }
                try handle(request, owner: owner, connectionID: connectionID, isConnected: isConnected)
                reply((try? JSONEncoder().encode(snapshot(for: connectionID))) ?? Data())
            } catch {
                var response = snapshot(for: connectionID)
                response.failure = (error as? PowerHelperFailure) ?? .commandFailed
                reply((try? JSONEncoder().encode(response)) ?? Data())
            }
        }
    }

    func disconnected(_ connectionID: UUID) {
        queue.async { [self] in
            removal.disconnected(connectionID)
            guard active?.connectionID == connectionID else { return }
            restore(reason: .appDisconnected)
        }
    }

    func terminate(_ completion: @escaping @Sendable () -> Void) {
        queue.async { [self] in
            removal.terminate()
            restore(reason: .appDisconnected)
            completion()
        }
    }

    func handle(
        _ request: PowerHelperRequest, owner: uid_t, connectionID: UUID, isConnected: @Sendable () -> Bool
    ) throws {
        guard journal != nil, isInitialized else { throw lastFailure ?? .journalUnavailable }
        switch request.command {
        case .status:
            guard request.options == nil, request.extensionSeconds == nil else { throw PowerHelperFailure.invalidRequest }
            if active == nil, record == nil {
                lowPowerAvailable = try backend.snapshot().lowPowerAvailable
            }
        case .begin:
            guard !removal.isRemoving, active == nil, record == nil else { throw PowerHelperFailure.alreadyManaged }
            guard let sessionID = request.sessionID, let options = request.options,
                  options.isValid, request.extensionSeconds == nil else { throw PowerHelperFailure.invalidRequest }
            try begin(sessionID: sessionID, options: options, owner: owner, connectionID: connectionID, isConnected: isConnected)
        case .renew:
            guard request.options == nil, let active, active.owner == owner,
                  active.connectionID == connectionID, active.sessionID == request.sessionID
            else { throw PowerHelperFailure.notSessionOwner }
            try renew(extensionSeconds: request.extensionSeconds)
        case .end:
            guard request.options == nil, request.extensionSeconds == nil else { throw PowerHelperFailure.invalidRequest }
            if let active {
                guard active.owner == owner, active.connectionID == connectionID,
                      active.sessionID == request.sessionID else { throw PowerHelperFailure.notSessionOwner }
            }
            restore(reason: nil)
            if record != nil { throw PowerHelperFailure.restorationPending }
        case .prepareForRemoval:
            guard request.options == nil, request.extensionSeconds == nil else { throw PowerHelperFailure.invalidRequest }
            if let active, active.owner != owner { throw PowerHelperFailure.notSessionOwner }
            removal.begin(requestedBy: connectionID)
            restore(reason: nil)
            if record != nil {
                removal.abandon()
                throw PowerHelperFailure.restorationPending
            }
        }
    }

    func snapshot() -> PowerHelperSnapshot {
        let state: PowerHelperState = journal == nil || !isInitialized ? .unavailable : active != nil ? .active : record != nil ? .restoring : .idle
        return PowerHelperSnapshot(
            state: state, sessionID: active?.sessionID, endsAt: active?.endsAt,
            leaseEndsAt: active.map { Date().addingTimeInterval(max(0, $0.leaseDeadline - uptime)) },
            lowPowerAvailable: lowPowerAvailable, failure: lastFailure
        )
    }

    private func snapshot(for connectionID: UUID) -> PowerHelperSnapshot {
        if let active, active.connectionID != connectionID {
            return .init(state: .unavailable, failure: .alreadyManaged)
        }
        return snapshot()
    }
    var uptime: TimeInterval { ProcessInfo.processInfo.systemUptime }
}

struct ActivePowerLease {
    let sessionID: UUID
    let connectionID: UUID
    let owner: uid_t
    let options: PowerSessionOptions
    var leaseDeadline: TimeInterval
    var sessionDeadline: TimeInterval?
    var endsAt: Date?
}
