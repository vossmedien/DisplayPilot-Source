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

        if isRunning || activeAutomationRunTask != nil {
            enqueueIndependentRules(matchingRules, context: context)
        } else {
            schedule(rules: matchingRules, context: context)
        }
    }

    func schedule(rules matchingRules: [AutomationRule], context: AutomationContext) {
        currentRuleIDs = Set(matchingRules.map(\.id))
        let scheduledGeneration = automationRunGeneration
        let task = Task { @MainActor [weak self] in
            guard let self, !Task.isCancelled, self.automationRunGeneration == scheduledGeneration else { return }
            defer {
                if self.automationRunGeneration == scheduledGeneration {
                    self.activeAutomationRunTask = nil
                    self.startNextRunIfIdle()
                }
            }
            _ = await runAwaitingCompletion(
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
        activeAutomationRunTask = task
    }

    private func selectedRuleForTest(context: AutomationContext) -> AutomationRule? {
        guard !isRunning, activeAutomationRunTask == nil else { return nil }
        guard let rule = selectedRule else {
            lastMessage = nil
            lastError = L10n.string("automation.test.noRule", "Keine Automation ausgewählt.")
            return nil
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
            return nil
        }
        return rule
    }

    private func testResult(_ names: [String]) -> String {
        L10n.format("automation.test.ran", "%@ getestet.", names.joined(separator: ", "))
    }

    @discardableResult
    func runSelectedRule(context: AutomationContext) -> Bool {
        guard let rule = selectedRuleForTest(context: context) else { return false }
        return run(rules: [rule], context: context, successMessage: testResult)
    }

    @discardableResult
    func runSelectedRuleAwaitingCompletion(context: AutomationContext) async -> Bool {
        guard let rule = selectedRuleForTest(context: context) else { return false }
        return await runAwaitingCompletion(rules: [rule], context: context, successMessage: testResult)
    }

    @discardableResult
    func runAwaitingCompletion(
        rules: [AutomationRule],
        context: AutomationContext,
        successMessage: ([String]) -> String
    ) async -> Bool {
        guard !isRunning, context.featureAccessProvider(.automation) else {
            lastMessage = nil
            lastError = L10n.string(
                "actions.feature.unavailable",
                "Diese Funktion ist derzeit nicht verfügbar."
            )
            return false
        }
        let generation = automationRunGeneration
        currentRuleIDs = Set(rules.map(\.id))
        isRunning = true
        defer {
            if generation == automationRunGeneration {
                isRunning = false
                if activeAutomationRunTask == nil { startNextRunIfIdle() }
            }
        }
        lastError = nil
        var executedRuleNames: [String] = []
        var errors: [String] = []

        for rule in rules {
            lastRunRuleID = rule.id
            DisplayPilotLog.automation.info("Running automation rule")

            if rule.isDryRun {
                executedRuleNames.append(L10n.format("automation.dryRunRule", "%@ (Testlauf)", rule.name))
                DiagnosticsEventStore.shared.recordRule(id: rule.id, failed: false, dryRun: true)
                continue
            }

            var ruleFailed = false
            for action in rule.actions {
                do {
                    guard !Task.isCancelled,
                          generation == automationRunGeneration,
                          context.featureAccessProvider(.automation)
                    else { return false }
                    try await performAwaitingCompletion(action, context: context)
                    guard !Task.isCancelled,
                          generation == automationRunGeneration,
                          context.featureAccessProvider(.automation)
                    else { return false }
                } catch {
                    guard !Task.isCancelled, generation == automationRunGeneration,
                          context.featureAccessProvider(.automation) else { return false }
                    errors.append((error as? ProcessRunnerError)?.diagnosticsDescription ?? error.localizedDescription)
                    ruleFailed = true
                    break
                }
            }
            DiagnosticsEventStore.shared.recordRule(id: rule.id, failed: ruleFailed)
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

        return errors.isEmpty
    }

    @discardableResult
    func run(
        rules: [AutomationRule],
        context: AutomationContext,
        successMessage: ([String]) -> String
    ) -> Bool {
        guard !isRunning, context.featureAccessProvider(.automation) else {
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
                DiagnosticsEventStore.shared.recordRule(id: rule.id, failed: false, dryRun: true)
                continue
            }

            let errorCountBeforeRule = errors.count
            for action in rule.actions {
                do {
                    try perform(action, context: context)
                } catch {
                    errors.append(error.localizedDescription)
                    break
                }
            }
            DiagnosticsEventStore.shared.recordRule(id: rule.id, failed: errors.count > errorCountBeforeRule)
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
}
