import Foundation

/// Observes the connected topology until it is stable and then restores the
/// layout bound to it, including a bounded follow-up pass for windows of apps
/// that were still launching.
@MainActor
extension WindowLayoutStore {
    func cancelPendingAutoRestore() {
        autoRestoreGeneration &+= 1
        autoRestoreTask?.cancel()
        autoRestoreTask = nil
        activeAutoRestoreTrigger = nil
    }

    /// Sleep and lock start a new session lifecycle, so the following wake or
    /// unlock may restore again.
    func beginSessionLifecycle() {
        lifecycleGeneration &+= 1
    }

    /// Starts one stability-gated restore attempt.
    ///
    /// Monitors announce themselves in several stages, often before macOS has
    /// settled arrangement, mirroring and scale. A single fixed delay therefore
    /// either read a half-connected topology (and silently skipped the restore)
    /// or applied frames into a layout that changed again right afterwards.
    func beginAutoRestore(
        trigger: WindowLayoutAutoRestoreTrigger,
        configurationSignature: String? = nil,
        displaySnapshot: @escaping @MainActor () -> DisplaySnapshot?,
        sleep: @escaping @MainActor (Duration) async -> Void = { duration in
            try? await Task.sleep(for: duration)
        },
        presentFeedback: @escaping @MainActor (WindowLayoutAutoRestoreOutcome) -> Void = { _ in }
    ) {
        guard canPerformWindowLayoutActions else {
            DisplayPilotLog.windows.info(
                "Auto-restore skipped because window layout actions are unavailable"
            )
            return
        }

        if let running = activeAutoRestoreTrigger {
            // Keep the stronger trigger. A screen event right after wake must
            // not cancel the wake restore and then skip the unchanged topology.
            if trigger.priority < running.priority { return }
            // Wake followed by unlock belongs to the same lifecycle: one restore.
            if trigger.isLifecycle, running.isLifecycle { return }
        }

        cancelPendingAutoRestore()
        let generation = autoRestoreGeneration
        let policy = autoRestorePolicy
        activeAutoRestoreTrigger = trigger
        autoRestoreTask = Task { @MainActor [weak self] in
            guard let self else { return }
            defer {
                if self.autoRestoreGeneration == generation {
                    self.autoRestoreTask = nil
                    self.activeAutoRestoreTrigger = nil
                }
            }

            var tracker = WindowLayoutTopologySettleTracker(
                requiredStableSamples: policy.requiredStableSamples
            )
            for _ in 0..<max(policy.maximumSampleCount, 1) {
                guard !Task.isCancelled, self.autoRestoreGeneration == generation else {
                    return
                }
                await sleep(policy.sampleInterval)
                guard !Task.isCancelled, self.autoRestoreGeneration == generation else {
                    return
                }
                guard let snapshot = displaySnapshot() else { continue }

                let observedKey = self.topologyKey(for: snapshot)
                self.observeTopology(observedKey)
                guard observedKey != nil, tracker.observe(observedKey) else { continue }

                guard let resolved = self.resolveAutoRestore(
                    for: snapshot,
                    force: false,
                    trigger: trigger,
                    configurationSignature: configurationSignature
                ) else {
                    return
                }
                guard self.topologyKey(for: snapshot) == resolved.topologyKey else {
                    // The arrangement moved again while we were deciding; the
                    // next screen-parameter event starts a fresh pass.
                    return
                }

                if let outcome = await self.performAutoRestore(
                    resolved: resolved,
                    policy: policy,
                    trigger: trigger,
                    displaySnapshot: displaySnapshot,
                    sleep: sleep
                ) {
                    presentFeedback(outcome)
                }
                return
            }
        }
    }

    private func performAutoRestore(
        resolved: ResolvedAutoRestore,
        policy: WindowLayoutAutoRestorePolicy,
        trigger: WindowLayoutAutoRestoreTrigger,
        displaySnapshot: @escaping @MainActor () -> DisplaySnapshot?,
        sleep: @escaping @MainActor (Duration) async -> Void
    ) async -> WindowLayoutAutoRestoreOutcome? {
        guard hasAccessibilityPermission else {
            let outcome = WindowLayoutAutoRestoreOutcome(
                status: .permissionMissing,
                layoutName: resolved.snapshot.name,
                restoredWindows: 0,
                missingWindows: 0,
                minimizedWindows: 0,
                unresolvedSpaces: 0
            )
            lastAutoRestoreOutcome = outcome
            DisplayPilotLog.windows.info(
                "Auto-restore skipped: Accessibility permission is missing"
            )
            return outcome
        }

        selectedSnapshotID = resolved.snapshot.id
        persist()

        var pendingIDs = Set(resolved.snapshot.windows.map(\.id))
        var restoredIDs: Set<String> = []
        var minimizedIDs: Set<String> = []
        var skippedIDs: Set<String> = []
        var movedBetweenSpaces = 0
        var unresolvedSpaces = 0
        var didAttempt = false
        var didFail = false

        for attempt in 0...max(policy.missingWindowRetryAttempts, 0) {
            if attempt > 0 {
                guard !pendingIDs.isEmpty else { break }
                await sleep(policy.missingWindowRetryDelay)
                guard !Task.isCancelled else { return nil }
                guard topologyKey(for: displaySnapshot() ?? .empty) == resolved.topologyKey else {
                    break
                }
            }

            didAttempt = true
            // DisplayPilot moves these windows itself; that motion must never
            // be recognised as a user shake, including during the retries.
            WindowShakeSuppression.shared.suppress(for: 1.5)
            guard let result = await restoreLayoutForAutoRestore(
                snapshot: resolved.snapshot,
                onlyItemIDs: pendingIDs,
                isAutoRestore: true
            ) else {
                didFail = true
                break
            }
            // Every saved window counts once, no matter how many passes ran.
            restoredIDs.formUnion(result.restoredItemIDs)
            minimizedIDs.formUnion(result.minimizedItemIDs)
            skippedIDs.formUnion(result.skippedItemIDs)
            movedBetweenSpaces = max(movedBetweenSpaces, result.movedBetweenSpaces)
            unresolvedSpaces = max(unresolvedSpaces, result.unresolvedSpaces)
            pendingIDs = Set(result.missingItemIDs)
            if pendingIDs.isEmpty {
                break
            }
        }

        // An aborted run has no consistent result: no marker, no feedback.
        guard !Task.isCancelled else { return nil }

        if didAttempt, !didFail || !restoredIDs.isEmpty {
            markAutoRestored(
                topologyKey: resolved.topologyKey,
                configurationSignature: resolved.configurationSignature
            )
            if trigger.isLifecycle {
                lastAutoRestoredLifecycleGeneration = lifecycleGeneration
            }
        }

        let outcome = WindowLayoutAutoRestoreOutcome(
            status: didFail && restoredIDs.isEmpty ? .failed : .restored,
            layoutName: resolved.snapshot.name,
            restoredWindows: restoredIDs.count,
            missingWindows: pendingIDs.count,
            minimizedWindows: minimizedIDs.count,
            unresolvedSpaces: unresolvedSpaces
        )
        lastAutoRestoreOutcome = outcome
        lastMessage = outcome.feedbackMessage
        DiagnosticsEventStore.shared.recordInfo(
            source: "WindowLayout",
            message: outcome.diagnosticsSummary
        )
        DisplayPilotLog.windows.info(
            "Auto-restore for topology \(resolved.topologyKey, privacy: .public) restored \(restoredIDs.count, privacy: .public), missing \(pendingIDs.count, privacy: .public), minimized \(minimizedIDs.count, privacy: .public), skipped \(skippedIDs.count, privacy: .public), Spaces moved \(movedBetweenSpaces, privacy: .public), unresolved Spaces \(unresolvedSpaces, privacy: .public), trigger \(trigger.rawValue, privacy: .public)"
        )
        return outcome
    }

    func setAutoRestoreEnabled(_ isEnabled: Bool, forSnapshotID snapshotID: String) {
        guard let index = snapshots.firstIndex(where: { $0.id == snapshotID }) else { return }
        snapshots[index].autoRestoreEnabled = isEnabled
        persist()
        if !isEnabled, lastAutoRestoredTopologyKey != nil {
            // Re-arming is a deliberate user action; a later topology event
            // restores again after the setting is switched back on.
            lastAutoRestoredTopologyKey = nil
        }
    }
}
