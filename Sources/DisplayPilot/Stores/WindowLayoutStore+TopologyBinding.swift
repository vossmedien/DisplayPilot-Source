import Foundation

extension WindowLayoutStore {
    func topologyKey(for displaySnapshot: DisplaySnapshot) -> String? {
        RememberedDisplayLayout(snapshot: displaySnapshot)?.topologyKey
    }

    func boundSnapshotID(for displaySnapshot: DisplaySnapshot) -> String? {
        guard let topologyKey = topologyKey(for: displaySnapshot) else {
            return nil
        }

        return settingsStore.settings.windowLayoutSnapshotIDByDisplayTopology[topologyKey]
    }

    func boundSnapshot(for displaySnapshot: DisplaySnapshot) -> WindowLayoutSnapshot? {
        snapshot(withID: boundSnapshotID(for: displaySnapshot))
    }

    func bindSnapshot(_ snapshotID: String, to displaySnapshot: DisplaySnapshot) {
        guard let topologyKey = topologyKey(for: displaySnapshot),
              snapshots.contains(where: { $0.id == snapshotID })
        else {
            return
        }

        settingsStore.setWindowLayoutSnapshot(snapshotID, forDisplayTopology: topologyKey)
        lastAutoRestoredTopologyKey = nil
    }

    func bindSelectedLayout(to displaySnapshot: DisplaySnapshot) {
        guard let selectedSnapshotID else {
            return
        }

        bindSnapshot(selectedSnapshotID, to: displaySnapshot)
    }

    /// Any observed topology change ends the previous restore, so returning to
    /// a topology - even a directly bound intermediate arrangement - restores
    /// again. Without this, only an *unbound* intermediate arrangement reset
    /// the marker and a quick re-plug silently skipped the restore.
    func observeTopology(_ topologyKey: String?) {
        guard observedTopologyKey != topologyKey else { return }
        observedTopologyKey = topologyKey
        lastAutoRestoredTopologyKey = nil
    }

    @discardableResult
    func restoreBoundLayoutIfAvailable(
        for displaySnapshot: DisplaySnapshot,
        force: Bool = false
    ) -> Bool {
        guard requireWindowLayoutActionAccess() else {
            return false
        }
        guard let autoRestore = resolveAutoRestore(for: displaySnapshot, force: force) else {
            return false
        }

        let didRestore = restore(snapshot: autoRestore.snapshot)
        if didRestore {
            lastAutoRestoredTopologyKey = autoRestore.topologyKey
        }
        return didRestore
    }

    struct ResolvedAutoRestore {
        let topologyKey: String
        let configurationSignature: String?
        let snapshot: WindowLayoutSnapshot
    }

    /// Shared decision for the synchronous path and the settle/retry path.
    func resolveAutoRestore(
        for displaySnapshot: DisplaySnapshot,
        force: Bool,
        trigger: WindowLayoutAutoRestoreTrigger = .topologyChange,
        configurationSignature: String? = nil
    ) -> ResolvedAutoRestore? {
        let topologyKey = topologyKey(for: displaySnapshot)
        observeTopology(topologyKey)

        guard let topologyKey else { return nil }
        guard let snapshotID = settingsStore.settings.windowLayoutSnapshotIDByDisplayTopology[topologyKey],
              let snapshot = snapshot(withID: snapshotID)
        else {
            return nil
        }
        guard snapshot.autoRestoreEnabled else {
            DisplayPilotLog.windows.info(
                "Auto-restore skipped because the bound layout disables it"
            )
            return nil
        }

        // Wake and the unlock that follows it belong to one session lifecycle.
        if trigger.restoresUnchangedTopology {
            guard lastAutoRestoredLifecycleGeneration != lifecycleGeneration else {
                return nil
            }
        }

        if !force && !trigger.restoresUnchangedTopology {
            let topologyChanged = lastAutoRestoredTopologyKey != topologyKey
            let signatureChanged = configurationSignature != nil
                && lastAutoRestoredConfigurationSignature != configurationSignature
            guard topologyChanged || signatureChanged else {
                return nil
            }
        }

        return ResolvedAutoRestore(
            topologyKey: topologyKey,
            configurationSignature: configurationSignature,
            snapshot: snapshot
        )
    }

    func markAutoRestored(
        topologyKey: String,
        configurationSignature: String?
    ) {
        lastAutoRestoredTopologyKey = topologyKey
        if let configurationSignature {
            lastAutoRestoredConfigurationSignature = configurationSignature
        }
    }
}
