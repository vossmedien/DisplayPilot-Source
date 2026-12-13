import Foundation

extension AutomationEventRouter {
    func pollCursorDisplayForAutomation() {
        guard !isSessionSecuritySuspended,
              Self.shouldPollCursorDisplay(rules: rulesProvider()) else { return }
        cursorDisplayRefresh()
        let currentID = cursorDisplayProvider()
        guard currentID != lastCursorDisplayID else { return }
        lastCursorDisplayID = currentID
        handle(.cursorDisplayChanged(displayID: currentID))
    }

    func pollFocusedWindowForAutomation() {
        guard !isSessionSecuritySuspended,
              Self.shouldPollFocusedWindow(rules: rulesProvider()) else { return }
        guard let snapshot = focusedWindowProvider() else {
            lastFocusedWindowKey = nil
            return
        }
        guard snapshot.stableKey != lastFocusedWindowKey else { return }
        lastFocusedWindowKey = snapshot.stableKey
        handle(.windowFocused(
            bundleIdentifier: snapshot.bundleIdentifier,
            windowTitleHash: snapshot.windowTitleHash
        ))
    }

    static func shouldPollCursorDisplay(rules: [AutomationRule]) -> Bool {
        rules.contains { rule in
            guard rule.isEnabled else { return false }
            if case .cursorDisplayChanged = rule.trigger { return true }
            return rule.conditions.contains { condition in
                if case .cursorOnDisplay = condition { return true }
                return false
            }
        }
    }

    static func shouldPollFocusedWindow(rules: [AutomationRule]) -> Bool {
        rules.contains { rule in
            guard rule.isEnabled, case .windowFocused = rule.trigger else { return false }
            return true
        }
    }

    static func focusedApplicationBundleIdentifiersToObserve(rules: [AutomationRule]) -> Set<String> {
        Set(rules.compactMap { rule in
            guard rule.isEnabled, case .appFocused(let identifier) = rule.trigger else { return nil }
            let normalized = identifier.normalizedAutomationBundleIdentifier
            return normalized.isEmpty ? nil : normalized
        })
    }

    func observePolledAutomationChanges() {
        reconcilePolledAutomationDemand()
    }

    func reconcilePolledAutomationDemand() {
        let rules = rulesProvider()
        let shouldRun = Self.shouldPollCursorDisplay(rules: rules)
            || Self.shouldPollFocusedWindow(rules: rules)
        guard isStarted, !isSessionSecuritySuspended, shouldRun else {
            polledAutomationTask?.cancel()
            polledAutomationTask = nil
            return
        }
        guard polledAutomationTask == nil else { return }

        polledAutomationTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                do {
                    try await Task.sleep(for: .milliseconds(750))
                } catch {
                    return
                }
                guard let self, !Task.isCancelled else { return }
                self.pollCursorDisplayForAutomation()
                self.pollFocusedWindowForAutomation()
            }
        }
    }
}
