import Foundation

protocol SettingsPersistenceCoordinating: Sendable {
    func schedule(_ settings: DisplayPilotSettings)
    func flush(_ settings: DisplayPilotSettings) throws
    func cancel()
}

final class SettingsPersistenceCoordinator: SettingsPersistenceCoordinating, @unchecked Sendable {
    private let defaults: UserDefaults
    private let delay: TimeInterval
    private let queue = DispatchQueue(label: "de.vossmedien.DisplayPilot.settings-persistence", qos: .utility)
    private let stateLock = NSLock()
    private let encodingLock = NSLock()
    private var pendingWorkItem: DispatchWorkItem?
    private var generation: UInt64 = 0

    init(defaults: UserDefaults, delay: TimeInterval = 0.25) {
        self.defaults = defaults
        self.delay = delay
    }

    func schedule(_ settings: DisplayPilotSettings) {
        stateLock.withLock {
            generation &+= 1
            let scheduledGeneration = generation
            let workItem = DispatchWorkItem { [weak self] in
                self?.write(settings, generation: scheduledGeneration)
            }
            pendingWorkItem?.cancel()
            pendingWorkItem = workItem
            queue.asyncAfter(deadline: .now() + delay, execute: workItem)
        }
    }

    func flush(_ settings: DisplayPilotSettings) throws {
        cancel()
        try encodingLock.withLock {
            let data = try JSONEncoder().encode(settings)
            defaults.set(data, forKey: DefaultsKey.settings)
            guard defaults.synchronize() else {
                throw SettingsPersistenceCoordinatorError.synchronizationFailed
            }
        }
    }

    func cancel() {
        stateLock.withLock {
            generation &+= 1
            pendingWorkItem?.cancel()
            pendingWorkItem = nil
        }
    }

    private func write(_ settings: DisplayPilotSettings, generation scheduledGeneration: UInt64) {
        do {
            try encodingLock.withLock {
                try stateLock.withLock {
                    guard generation == scheduledGeneration else { return }
                    let data = try JSONEncoder().encode(settings)
                    defaults.set(data, forKey: DefaultsKey.settings)
                    pendingWorkItem = nil
                }
            }
        } catch {
            let detail = PrivacyRedactor.redactSensitiveText(error.localizedDescription)
            DisplayPilotLog.settings.error("Failed to persist settings: \(detail, privacy: .public)")
        }
    }
}

private enum SettingsPersistenceCoordinatorError: Error {
    case synchronizationFailed
}
