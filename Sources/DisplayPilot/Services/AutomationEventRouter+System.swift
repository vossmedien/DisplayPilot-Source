import Foundation

extension AutomationEventRouter {
    func pollSystemForAutomation() {
        guard !isSessionSecuritySuspended else { return }
        let rules = rulesProvider()
        if Self.usesNetworkTrigger(rules) {
            let value = networkSSIDProvider()
            if value != lastNetworkSSID {
                lastNetworkSSID = value
                handle(.networkSSIDChanged(value))
            }
        }
        if systemHealthStore == nil,
           Self.usesPowerTrigger(rules),
           let value = powerSourceProvider(),
           value != lastPowerSource {
            lastPowerSource = value
            handle(.powerSourceChanged(value))
        }
        if Self.usesScheduleTrigger(rules) {
            let now = dateProvider()
            let key = Int(now.timeIntervalSince1970 / 60)
            if key != lastScheduleMinuteKey {
                lastScheduleMinuteKey = key
                handle(.scheduled(now))
            }
        }
    }

    static func usesNetworkTrigger(_ rules: [AutomationRule]) -> Bool {
        rules.contains { $0.isEnabled && $0.trigger.kind == .networkSSID }
    }

    static func usesPowerTrigger(_ rules: [AutomationRule]) -> Bool {
        rules.contains { $0.isEnabled && $0.trigger.kind == .powerSource }
    }

    static func usesScheduleTrigger(_ rules: [AutomationRule]) -> Bool {
        rules.contains { $0.isEnabled && $0.trigger.kind == .schedule }
    }

    func primeSystemAutomationState() {
        guard !isSessionSecuritySuspended else { return }
        lastNetworkSSID = networkSSIDProvider()
        lastPowerSource = systemHealthStore == nil ? powerSourceProvider() : nil
        lastScheduleMinuteKey = Int(dateProvider().timeIntervalSince1970 / 60)
    }

    func observeSystemAutomationChanges() {
        reconcileSystemPollingDemand()
    }

    func reconcileSystemPollingDemand() {
        let rules = rulesProvider()
        let shouldRun = Self.usesNetworkTrigger(rules)
            || Self.usesPowerTrigger(rules)
            || Self.usesScheduleTrigger(rules)
        guard isStarted, !isSessionSecuritySuspended, shouldRun else {
            systemAutomationTask?.cancel()
            systemAutomationTask = nil
            return
        }
        guard systemAutomationTask == nil else { return }

        systemAutomationTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                do {
                    try await Task.sleep(for: .seconds(15))
                } catch {
                    return
                }
                guard let self, !Task.isCancelled else { return }
                self.pollSystemForAutomation()
            }
        }
    }
}
