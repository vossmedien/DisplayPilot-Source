import Foundation

@MainActor
final class SystemHealthStore: ObservableObject {
    @Published private(set) var snapshot: SystemHealthSnapshot?
    @Published private(set) var activeDemand: SystemHealthDemand = []
    @Published private(set) var isFeatureEnabled: Bool

    private let provider: any SystemHealthProviding
    private var automationDemand: SystemHealthDemand = []
    private var visibleSurfaces: Set<String> = []

    init(
        provider: any SystemHealthProviding = NativeSystemHealthProvider(),
        isFeatureEnabled: Bool = false
    ) {
        self.provider = provider
        self.isFeatureEnabled = isFeatureEnabled
    }

    func setFeatureEnabled(_ enabled: Bool) {
        guard isFeatureEnabled != enabled else { return }
        isFeatureEnabled = enabled
        reconcile()
    }

    func setAutomationDemand(_ demand: SystemHealthDemand) {
        guard automationDemand != demand else { return }
        automationDemand = demand
        reconcile()
    }

    func setSurface(_ identifier: String, visible: Bool) {
        if visible {
            visibleSurfaces.insert(identifier)
        } else {
            visibleSurfaces.remove(identifier)
        }
        reconcile()
    }

    func stop() {
        automationDemand = []
        visibleSurfaces.removeAll()
        activeDemand = []
        snapshot = nil
        provider.stop()
    }

    var canInjectQABatteryCrossing: Bool {
        (provider as? any SystemHealthQAInjecting)?.canInjectQABatteryCrossing == true
    }

    @discardableResult
    func injectQABatteryCrossing() -> Bool {
        (provider as? any SystemHealthQAInjecting)?.injectQABatteryCrossing() == true
    }

    private func reconcile() {
        guard isFeatureEnabled else {
            activeDemand = []
            snapshot = nil
            provider.stop()
            return
        }
        let requested = visibleSurfaces.isEmpty ? automationDemand : automationDemand.union(.all)
        guard requested != activeDemand else { return }
        activeDemand = requested
        guard !requested.isEmpty else {
            snapshot = nil
            provider.stop()
            return
        }
        provider.start(demand: requested) { [weak self] snapshot in
            self?.snapshot = snapshot
        }
    }
}
