import Foundation

extension AutomationStore {
    static func evaluationState(
        displayStore: DisplayStore,
        inputSwitchStore: InputSwitchStore,
        dimmingStore: DimmingStore,
        workspaceProfileStore: WorkspaceProfileStore,
        systemHealthSnapshot: SystemHealthSnapshot? = nil
    ) -> AutomationEvaluationState {
        let connectedKeys = displayStore.snapshot.displays.isEmpty
            ? Set(dimmingStore.displays.flatMap(displayKeys(for:)))
            : Set(displayStore.snapshot.displays.flatMap(displayKeys(for:)))
        let cursorKeys = Set(dimmingStore.displays
            .filter { $0.id == dimmingStore.focusedDisplayID }
            .flatMap(displayKeys(for:)))
        let scope = displayStore.snapshot.state.workspaceScope
        let activeKeys = displayStore.snapshot.displays.isEmpty
            ? Set(dimmingStore.displays.flatMap(displayKeys(for:)))
            : Set(displayStore.snapshot.displays.filter(\.isWorkspaceActive).flatMap(displayKeys(for:)))
        let activeExternalDisplays = activeManagedExternalDisplays(
            from: displayStore.snapshot,
            fallback: displayStore.snapshot.state.activeExternalDisplays ?? []
        )

        return AutomationEvaluationState(
            workspaceScope: scope,
            activeExternalDisplays: activeExternalDisplays,
            activeDisplayKeys: activeKeys,
            activeWorkspaceProfileID: workspaceProfileStore.activeProfileID,
            activeInputRouteProfileID: inputSwitchStore.activeRoutingProfileID,
            connectedDisplayKeys: connectedKeys,
            cursorDisplayKeys: cursorKeys,
            systemHealth: systemHealthSnapshot
        )
    }

    static func displayKeys(for display: DimmableDisplay) -> [String] {
        var keys = [
            String(display.id),
            "display-\(display.id)"
        ]

        if let persistentID = display.persistentID {
            keys.append(persistentID)
            if let identity = DisplayIdentity.identity(forPersistentID: persistentID) {
                keys.append(identity.id)
            }
        }

        return Array(Set(keys))
    }

    static func displayKeys(for connection: DisplayConnection) -> [String] {
        var keys = [
            String(connection.displayID),
            "display-\(connection.displayID)",
            connection.key
        ]

        if let persistentID = connection.persistentID {
            keys.append(persistentID)
            if let identity = DisplayIdentity.identity(forPersistentID: persistentID) {
                keys.append(identity.id)
            }
        }

        return Array(Set(keys))
    }

    static func activeManagedExternalDisplays(
        from snapshot: DisplaySnapshot,
        fallback: Set<ManagedExternalDisplay>
    ) -> Set<ManagedExternalDisplay> {
        guard !snapshot.displays.isEmpty else {
            return fallback
        }

        return Set(snapshot.displays.compactMap { connection in
            guard connection.isWorkspaceActive,
                  !connection.isBuiltIn,
                  let persistentID = connection.persistentID
            else {
                return nil
            }

            if persistentID == DisplayIdentity.lg.id {
                return .lg
            }

            if persistentID == DisplayIdentity.ultrawide.id {
                return .ultrawide
            }

            return nil
        })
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

    // Coalesce duplicate notifications during hardware changes. Do not feed a
    // rule its own trigger, or replay a rule that was edited while waiting.
    func enqueueIndependentRules(_ matches: [AutomationRule], context: AutomationContext) {
        let scheduled = Set(pendingRuns.flatMap { $0.0.map(\.id) }).union(currentRuleIDs)
        let independent = matches.filter { !scheduled.contains($0.id) }
        if !independent.isEmpty { pendingRuns.append((independent, context)) }
    }

    func startNextRunIfIdle() {
        guard !isRunning, activeAutomationRunTask == nil else { return }
        currentRuleIDs.removeAll()
        while !pendingRuns.isEmpty {
            let (pending, context) = pendingRuns.removeFirst()
            guard context.featureAccessProvider(.automation) else { continue }
            let state = Self.evaluationState(
                displayStore: context.displayStore,
                inputSwitchStore: context.inputSwitchStore,
                dimmingStore: context.dimmingStore,
                workspaceProfileStore: context.workspaceProfileStore,
                systemHealthSnapshot: context.systemHealthStore?.snapshot
            )
            let valid = pending.filter { rule in
                rules.contains(rule) && rule.conditions.allSatisfy { $0.isSatisfied(by: state) }
            }
            if !valid.isEmpty {
                schedule(rules: valid, context: context)
                return
            }
        }
    }
}
