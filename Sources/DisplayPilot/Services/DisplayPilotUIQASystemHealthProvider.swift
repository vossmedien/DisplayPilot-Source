import Foundation

enum DisplayPilotUIQASystemHealthScenario: String, Equatable, Sendable {
    case batteryCrossing = "battery-crossing"
}

/// Deterministic, internal-only provider for installed UI acceptance. It is
/// constructed only by `DisplayPilotUIQAMode`; production profiles always use
/// `NativeSystemHealthProvider`.
@MainActor
final class DisplayPilotUIQASystemHealthProvider: SystemHealthProviding, SystemHealthQAInjecting {
    private var demand: SystemHealthDemand = []
    private var onUpdate: (@MainActor (SystemHealthSnapshot) -> Void)?
    private var didInjectBatteryCrossing = false

    var canInjectQABatteryCrossing: Bool {
        !didInjectBatteryCrossing && demand.contains(.power) && onUpdate != nil
    }

    func start(
        demand: SystemHealthDemand,
        onUpdate: @escaping @MainActor (SystemHealthSnapshot) -> Void
    ) {
        self.demand = demand
        self.onUpdate = onUpdate
        onUpdate(snapshot(batteryLevelPercent: 80))
    }

    func stop() {
        demand = []
        onUpdate = nil
    }

    @discardableResult
    func injectQABatteryCrossing() -> Bool {
        guard canInjectQABatteryCrossing, let onUpdate else { return false }
        didInjectBatteryCrossing = true
        onUpdate(snapshot(batteryLevelPercent: 10))
        return true
    }

    private func snapshot(batteryLevelPercent: Double) -> SystemHealthSnapshot {
        SystemHealthSnapshot(
            batteryLevelPercent: demand.contains(.power) ? batteryLevelPercent : nil,
            powerSource: demand.contains(.power) ? .battery : nil,
            thermalState: demand.contains(.thermal) ? .nominal : nil,
            memoryPressure: demand.contains(.memory) ? .normal : nil,
            freeStorageBytes: demand.contains(.storage) ? 256 * 1_000_000_000 : nil,
            networkAvailable: demand.contains(.network) ? true : nil,
            networkInterfaceClass: demand.contains(.network) ? .wifi : nil,
            updatedAt: Date(timeIntervalSince1970: 1_787_300_000)
        )
    }
}
