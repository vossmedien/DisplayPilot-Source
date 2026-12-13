import Foundation

extension WindowLayoutStore {
    @discardableResult
    func captureNewLayout(
        named name: String? = nil,
        displaySnapshot: DisplaySnapshot? = nil
    ) -> WindowLayoutSnapshot? {
        guard requireWindowLayoutActionAccess() else {
            return nil
        }
        let snapshotName = normalizedName(name ?? defaultSnapshotName())
        beginWork()

        do {
            var snapshot = try service.captureLayout(named: snapshotName)
            snapshot = includingWindowTabGroups(snapshot)
            snapshots.append(snapshot)
            selectedSnapshotID = snapshot.id
            lastMessage = L10n.format(
                "windows.layout.saved",
                "%@ gespeichert (%d Fenster).",
                snapshot.name,
                snapshot.windows.count
            )
            DisplayPilotLog.windows.info("Captured window layout with \(snapshot.windows.count, privacy: .public) windows")
            persist()
            if let displaySnapshot {
                bindSnapshot(snapshot.id, to: displaySnapshot)
            }
            isWorking = false
            return snapshot
        } catch {
            lastError = error.localizedDescription
            isWorking = false
            return nil
        }
    }

    func updateSelectedLayout(displaySnapshot: DisplaySnapshot? = nil) {
        guard requireWindowLayoutActionAccess() else {
            return
        }
        guard let selectedSnapshot,
              let index = snapshots.firstIndex(where: { $0.id == selectedSnapshot.id })
        else {
            lastError = L10n.string("windows.layout.noneSelected", "Kein Fensterlayout ausgewählt.")
            return
        }

        beginWork()

        do {
            var updated = try service.captureLayout(named: selectedSnapshot.name)
            updated = includingWindowTabGroups(updated)
            updated.id = selectedSnapshot.id
            updated.name = selectedSnapshot.name
            updated.isProtected = selectedSnapshot.isProtected
            snapshots[index] = updated
            selectedSnapshotID = updated.id
            lastMessage = L10n.format(
                "windows.layout.updated",
                "%@ aktualisiert (%d Fenster).",
                updated.name,
                updated.windows.count
            )
            DisplayPilotLog.windows.info("Updated window layout with \(updated.windows.count, privacy: .public) windows")
            persist()
            if let displaySnapshot {
                bindSnapshot(updated.id, to: displaySnapshot)
            }
        } catch {
            lastError = error.localizedDescription
        }

        isWorking = false
    }

    func duplicateSelectedLayout() {
        clearStatus()

        guard var selectedSnapshot else {
            lastError = L10n.string("windows.layout.noneSelected", "Kein Fensterlayout ausgewählt.")
            return
        }

        selectedSnapshot.id = UUID().uuidString
        selectedSnapshot.name = L10n.format("windows.layout.copyName", "%@ Kopie", selectedSnapshot.name)
        selectedSnapshot.isProtected = false
        selectedSnapshot.capturedAt = Date()
        snapshots.append(selectedSnapshot)
        selectedSnapshotID = selectedSnapshot.id
        lastMessage = L10n.format("windows.layout.duplicated", "%@ dupliziert.", selectedSnapshot.name)
        persist()
    }

    func removeSelectedLayout() {
        clearStatus()

        guard let selectedSnapshot,
              !selectedSnapshot.isProtected
        else {
            return
        }

        snapshots.removeAll { $0.id == selectedSnapshot.id }
        selectedSnapshotID = snapshots.first?.id
        lastMessage = L10n.format("windows.layout.removed", "%@ entfernt.", selectedSnapshot.name)
        persist()
    }

    func renameSelectedLayout(_ name: String) {
        guard let selectedSnapshot,
              let index = snapshots.firstIndex(where: { $0.id == selectedSnapshot.id })
        else {
            return
        }

        snapshots[index].name = normalizedName(name)
        lastError = nil
        persist()
    }

    func setRestorationPolicyForSelectedLayout(_ policy: WindowRestorationPolicy) {
        guard let selectedSnapshot,
              let index = snapshots.firstIndex(where: { $0.id == selectedSnapshot.id })
        else {
            lastError = L10n.string("windows.layout.noneSelected", "Kein Fensterlayout ausgewählt.")
            return
        }

        for windowIndex in snapshots[index].windows.indices {
            snapshots[index].windows[windowIndex].restorationPolicy = policy
        }
        lastMessage = L10n.format(
            "windows.layout.restorePolicy.updated",
            "Wiederherstellung für %@ auf %@ gesetzt.",
            snapshots[index].name,
            policy.title
        )
        lastError = nil
        persist()
    }

    private func includingWindowTabGroups(
        _ snapshot: WindowLayoutSnapshot
    ) -> WindowLayoutSnapshot {
        guard let windowTabGroupLayoutManager else { return snapshot }
        var enriched = snapshot
        enriched.windowTabGroups = windowTabGroupLayoutManager.captureGroupsForWindowLayout()
        enriched.includesWindowTabGroups = true
        return enriched
    }
}
