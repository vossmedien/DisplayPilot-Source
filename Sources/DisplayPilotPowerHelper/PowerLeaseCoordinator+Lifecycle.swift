import DisplayPilotPowerIPC
import Foundation

extension PowerLeaseCoordinator {
    func begin(
        sessionID: UUID, options: PowerSessionOptions, owner: uid_t,
        connectionID: UUID, isConnected: @Sendable () -> Bool
    ) throws {
        let deadline = uptime + 25
        try PowerEnvironment.validate(owner: owner, allowsBattery: options.allowsBattery)
        let initial = try backend.snapshot()
        lowPowerAvailable = initial.lowPowerAvailable
        let changes = try initial.changes(lowPower: options.enablesLowPowerMode)
        let planned = PowerRecoveryRecord(sessionID: sessionID, ownerUID: owner, changes: changes)
        // Durable intent precedes every possible global mutation, including a crash during pmset.
        try journal?.write(planned)
        record = planned
        var phase = "before-write"
        do {
            for (index, change) in changes.enumerated() {
                guard isConnected(), uptime < deadline else { throw PowerHelperFailure.appDisconnected }
                guard try backend.snapshot().values[change.setting] == change.previous else {
                    throw PowerHelperFailure.settingsChanged
                }
                guard isConnected(), uptime < deadline else { throw PowerHelperFailure.appDisconnected }
                record?.changes[index].hasWriteIntent = true
                if let record { try journal?.write(record) }
                phase = "write-\(change.setting.rawValue)"
                try backend.set(change.setting, value: change.applied)
                phase = "verify-\(change.setting.rawValue)"
                guard try backend.waitForValue(change.setting, expected: change.applied) else {
                    throw PowerHelperFailure.commandFailed
                }
            }
            guard isConnected(), uptime < deadline else { throw PowerHelperFailure.appDisconnected }
            try PowerEnvironment.validate(owner: owner, allowsBattery: options.allowsBattery)
            active = ActivePowerLease(
                sessionID: sessionID, connectionID: connectionID, owner: owner, options: options,
                leaseDeadline: uptime + PowerHelperLimits.leaseSeconds,
                sessionDeadline: options.durationSeconds.map { uptime + $0 },
                endsAt: options.durationSeconds.map { Date().addingTimeInterval($0) }
            )
            lastFailure = nil
        } catch {
            let failure = (error as? PowerHelperFailure) ?? .commandFailed
            Self.logger.error("Power session begin failed: \(phase, privacy: .public), \(failure.rawValue, privacy: .public)")
            restore(reason: (error as? PowerHelperFailure) ?? .commandFailed)
            throw error
        }
    }

    func renew(extensionSeconds: TimeInterval?) throws {
        guard var lease = active else { throw PowerHelperFailure.notSessionOwner }
        if let extensionSeconds {
            guard extensionSeconds.isFinite, (60...86_400).contains(extensionSeconds) else {
                throw PowerHelperFailure.invalidRequest
            }
        }
        do { try validate(lease) }
        catch {
            restore(reason: (error as? PowerHelperFailure) ?? .commandFailed)
            throw error
        }
        if let extensionSeconds {
            let remaining = max(0, (lease.sessionDeadline ?? uptime) - uptime)
            let extended = min(86_400, remaining + extensionSeconds)
            lease.sessionDeadline = uptime + extended
            lease.endsAt = Date().addingTimeInterval(extended)
        }
        lease.leaseDeadline = uptime + PowerHelperLimits.leaseSeconds
        active = lease
    }

    func tick() {
        guard journal != nil, isInitialized else { return }
        if let active {
            do {
                try validate(active)
                let current = try backend.snapshot()
                guard record?.changes.allSatisfy({ $0.isFinished || current.values[$0.setting] == $0.applied }) == true else {
                    throw PowerHelperFailure.settingsChanged
                }
            } catch {
                restore(reason: (error as? PowerHelperFailure) ?? .commandFailed)
            }
        } else if record != nil {
            restore(reason: lastFailure)
        }
    }

    private func validate(_ lease: ActivePowerLease) throws {
        guard lease.leaseDeadline > uptime else { throw PowerHelperFailure.leaseExpired }
        if let deadline = lease.sessionDeadline, deadline <= uptime { throw PowerHelperFailure.sessionExpired }
        try PowerEnvironment.validate(owner: lease.owner, allowsBattery: lease.options.allowsBattery)
    }

    func restore(reason: PowerHelperFailure?) {
        // These settings are machine-wide. Roll back our recorded change even after
        // logout/user switch; keeping disablesleep enabled would leak the old lease.
        // pmset has no atomic compare-and-set. Observable foreign values are skipped,
        // but a concurrent writer between our read and write cannot be distinguished.
        active = nil
        lastFailure = reason
        guard var pending = record, let journal else { return }
        do {
            for index in pending.changes.indices.reversed() where !pending.changes[index].isFinished {
                let change = pending.changes[index]
                if !change.hasWriteIntent {
                    pending.changes[index].isFinished = true
                    try journal.write(pending)
                    record = pending
                    continue
                }
                let current = try backend.snapshot()
                guard let value = current.values[change.setting] else { throw PowerHelperFailure.restorationPending }
                if value == change.applied {
                    try backend.set(change.setting, value: change.previous)
                    guard try backend.waitForValue(change.setting, expected: change.previous) else {
                        throw PowerHelperFailure.restorationPending
                    }
                } else if value != change.previous {
                    // Preserve an observable foreign value instead of restoring over it.
                    lastFailure = .settingsChanged
                }
                pending.changes[index].isFinished = true
                try journal.write(pending)
                record = pending
            }
            try journal.clear()
            record = nil
            if lastFailure == .restorationPending { lastFailure = nil }
        } catch {
            let failure = (error as? PowerHelperFailure) ?? .restorationPending
            Self.logger.error("Power session restoration pending: \(failure.rawValue, privacy: .public)")
            // Keep the journal and retry on the independent watchdog/relaunch. Never report idle.
            lastFailure = .restorationPending
        }
    }
}
