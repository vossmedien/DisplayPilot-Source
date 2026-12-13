import Foundation

extension AutomationStore {
    func handle(_ event: AutomationEvent, context: AutomationContext, now: Date = Date()) {
        let state = Self.evaluationState(
            displayStore: context.displayStore,
            inputSwitchStore: context.inputSwitchStore,
            dimmingStore: context.dimmingStore,
            workspaceProfileStore: context.workspaceProfileStore,
            systemHealthSnapshot: context.systemHealthStore?.snapshot
        )
        lastEventSummary = title(for: event)

        let matchingRules = eligibleRules(for: event, state: state, now: now, recordsRun: true)
        guard !matchingRules.isEmpty else {
            return
        }

        run(
            rules: matchingRules,
            context: context
        ) { executedRuleNames in
            L10n.format(
                "automation.ran",
                "%d Automationen ausgeführt: %@",
                executedRuleNames.count,
                executedRuleNames.joined(separator: ", ")
            )
        }
    }

    @discardableResult
    func runSelectedRule(context: AutomationContext) -> Bool {
        guard let rule = selectedRule else {
            lastMessage = nil
            lastError = L10n.string("automation.test.noRule", "Keine Automation ausgewählt.")
            return false
        }

        let state = Self.evaluationState(
            displayStore: context.displayStore,
            inputSwitchStore: context.inputSwitchStore,
            dimmingStore: context.dimmingStore,
            workspaceProfileStore: context.workspaceProfileStore,
            systemHealthSnapshot: context.systemHealthStore?.snapshot
        )
        lastEventSummary = L10n.string("automation.event.manualTest", "Manueller Test")

        guard rule.conditions.allSatisfy({ $0.isSatisfied(by: state) }) else {
            lastMessage = nil
            lastError = L10n.format(
                "automation.test.conditionsNotMet",
                "%@ nicht ausgeführt: Bedingungen nicht erfüllt.",
                rule.name
            )
            return false
        }

        return run(
            rules: [rule],
            context: context
        ) { executedRuleNames in
            L10n.format(
                "automation.test.ran",
                "%@ getestet.",
                executedRuleNames.joined(separator: ", ")
            )
        }
    }

    @discardableResult
    func run(
        rules: [AutomationRule],
        context: AutomationContext,
        successMessage: ([String]) -> String
    ) -> Bool {
        guard context.featureAccessProvider(.automation) else {
            lastMessage = nil
            lastError = L10n.string(
                "actions.feature.unavailable",
                "Diese Funktion ist derzeit nicht verfügbar."
            )
            return false
        }
        isRunning = true
        lastError = nil

        var executedRuleNames: [String] = []
        var errors: [String] = []

        for rule in rules {
            lastRunRuleID = rule.id
            DisplayPilotLog.automation.info("Running automation rule")

            if rule.isDryRun {
                executedRuleNames.append(L10n.format("automation.dryRunRule", "%@ (Testlauf)", rule.name))
                continue
            }

            for action in rule.actions {
                do {
                    try perform(action, context: context)
                } catch {
                    errors.append(error.localizedDescription)
                }
            }
            executedRuleNames.append(rule.name)
        }

        if errors.isEmpty {
            lastMessage = successMessage(executedRuleNames)
            DiagnosticsEventStore.shared.recordInfo(source: "Automation", message: lastMessage)
        } else {
            lastError = errors.joined(separator: "\n")
            lastMessage = executedRuleNames.isEmpty ? nil : executedRuleNames.joined(separator: ", ")
            DiagnosticsEventStore.shared.recordError(source: "Automation", message: lastError)
            DiagnosticsEventStore.shared.recordInfo(source: "Automation", message: lastMessage)
        }

        isRunning = false
        return errors.isEmpty
    }

    func eligibleRules(
        for event: AutomationEvent,
        state: AutomationEvaluationState,
        now: Date = Date(),
        recordsRun: Bool = false
    ) -> [AutomationRule] {
        var matching: [AutomationRule] = []
        for rule in rules {
            guard rule.isEnabled else { continue }
            let triggerMatches: Bool
            if case .systemHealthChanged(let previous, let current) = event,
               !rule.trigger.systemHealthDemand.isEmpty {
                let transition = rule.trigger.evaluateSystemHealthTransition(
                    previous: previous,
                    current: current,
                    armed: healthTriggerArmedByRuleID[rule.id]
                )
                healthTriggerArmedByRuleID[rule.id] = transition.armed
                triggerMatches = transition.matches
            } else {
                triggerMatches = rule.trigger.matches(event)
            }
            guard triggerMatches,
                  rule.conditions.allSatisfy({ $0.isSatisfied(by: state) })
            else { continue }

            if let lastRun = lastRunByRuleID[rule.id] {
                let elapsed = now.timeIntervalSince(lastRun) * 1_000
                let minimumInterval = max(rule.debounceMilliseconds, rule.cooldownMilliseconds)
                guard elapsed >= Double(minimumInterval) else {
                    continue
                }
            }
            matching.append(rule)
        }

        if recordsRun {
            for rule in matching {
                lastRunByRuleID[rule.id] = now
            }
        }

        return matching
    }

    func title(for event: AutomationEvent) -> String {
        switch event {
        case .hotKey(let action):
            return L10n.format("automation.event.hotKey", "Hotkey: %@", action.title)
        case .shortcut(let shortcut):
            return L10n.format("automation.event.shortcut", "Shortcut: %@", shortcut.displayTitle)
        case .displaySetChanged:
            return L10n.string("automation.event.displaySetChanged", "Display-Set geändert")
        case .wakeOrUnlock:
            return L10n.string("automation.event.wakeOrUnlock", "Wake/Unlock")
        case .dockingChanged(let isDocked):
            return isDocked
                ? L10n.string("automation.event.docked", "Docking erkannt")
                : L10n.string("automation.event.undocked", "Undocking erkannt")
        case .networkSSIDChanged(let ssid):
            return L10n.format("automation.event.network", "WLAN gewechselt: %@", ssid ?? "–")
        case .powerSourceChanged(let source):
            return source == .externalPower
                ? L10n.string("automation.event.externalPower", "Netzteil verbunden")
                : L10n.string("automation.event.battery", "Batteriebetrieb")
        case .systemHealthChanged(_, let current):
            return SystemHealthPresentation.summary(current)
        case .scheduled(let date):
            return L10n.format("automation.event.scheduled", "Zeitplan: %@", date.formatted(date: .omitted, time: .shortened))
        case .appFocused(let bundleIdentifier):
            return L10n.format("automation.event.appFocused", "App fokussiert: %@", bundleIdentifier)
        case .windowFocused(let bundleIdentifier, _):
            let identifier = bundleIdentifier?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            return identifier.isEmpty
                ? L10n.string("automation.event.windowFocusedAny", "Fenster fokussiert")
                : L10n.format("automation.event.windowFocused", "Fenster fokussiert: %@", identifier)
        case .cursorDisplayChanged:
            return L10n.string("automation.event.cursorDisplayChanged", "Cursor-Display geändert")
        case .workspaceProfileChanged(let profileID):
            return L10n.format("automation.event.profileChanged", "Profil gewechselt: %@", profileID)
        case .windowSwitcherSelection(let bundleIdentifier):
            let identifier = bundleIdentifier?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            return identifier.isEmpty
                ? L10n.string("automation.event.windowSwitcherSelectionAny", "Fensterwechsler-Auswahl")
                : L10n.format("automation.event.windowSwitcherSelection", "Fensterwechsler-Auswahl: %@", identifier)
        case .clipboardCaptured(let metadata):
            return L10n.format(
                "automation.event.clipboardCaptured",
                "Zwischenablage erfasst: %@",
                metadata.kind.localizedTitle
            )
        }
    }
}
