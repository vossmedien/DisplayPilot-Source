import Combine
import Foundation

extension AutomationEventRouter {
    func observeSystemHealthChanges() {
        guard !isSessionSecuritySuspended, let systemHealthStore else { return }
        lastSystemHealthSnapshot = systemHealthStore.snapshot
        systemHealthStore.$snapshot
            .compactMap { $0 }
            .removeDuplicates()
            .sink { [weak self] snapshot in
                Task { @MainActor in self?.handleSystemHealthSnapshot(snapshot) }
            }
            .store(in: &cancellables)
        reconcileSystemHealthDemand()
    }

    func reconcileSystemHealthDemand() {
        guard isStarted, !isSessionSecuritySuspended else {
            systemHealthStore?.setAutomationDemand([])
            return
        }
        systemHealthStore?.setAutomationDemand(rulesProvider().enabledSystemHealthDemand)
    }

    private func handleSystemHealthSnapshot(_ snapshot: SystemHealthSnapshot) {
        guard !isSessionSecuritySuspended else { return }
        defer { lastSystemHealthSnapshot = snapshot }
        guard let previous = lastSystemHealthSnapshot, previous != snapshot else { return }
        if let oldPower = previous.powerSource,
           let newPower = snapshot.powerSource,
           oldPower != newPower {
            handle(.powerSourceChanged(newPower))
        }
        handle(.systemHealthChanged(previous: previous, current: snapshot))
    }
}
