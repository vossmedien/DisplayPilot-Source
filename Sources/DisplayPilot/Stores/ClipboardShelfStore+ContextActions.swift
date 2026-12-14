import AppKit
import Foundation
import ImageIO

@MainActor
extension ClipboardShelfStore {
    /// A context menu belongs to the clicked entry, but acts on the whole
    /// multi-selection when the clicked entry is part of it.
    func contextItemIDs(for itemID: String) -> [String] {
        let selected = isSelectingForDeletion
            ? selectedDeletionItemIDs
            : sequenceSelectionItemIDs
        return selected.contains(itemID) ? selected : [itemID]
    }

    func openPreview(itemID: String) {
        guard containsEntry(itemID) else { return }
        selectedItemID = itemID
        previewedItemID = itemID
    }

    func closePreview() {
        previewedItemID = nil
    }

    func commit(
        itemID: String,
        asPlainText: Bool = false,
        copyOnly: Bool = false
    ) {
        guard containsEntry(itemID) else { return }
        selectedItemID = itemID
        commitSelection(asPlainText: asPlainText, copyOnly: copyOnly)
    }

    func toggleCollection(_ collectionID: String, itemID: String) {
        guard containsEntry(itemID) else { return }
        selectedItemID = itemID
        toggleCollection(collectionID)
    }

    func hasCollection(_ collectionID: String, itemID: String) -> Bool {
        rawItemsByID[itemID]?.collectionIDs.contains(collectionID) == true
            || snippetsByCellID[itemID]?.collectionIDs.contains(collectionID) == true
    }

    func saveAsSnippet(itemID: String) {
        guard rawItemsByID[itemID] != nil else { return }
        selectedItemID = itemID
        saveSelectionAsSnippet()
    }

    func delete(itemID: String) {
        guard containsEntry(itemID) else { return }
        if isSelectingForDeletion { clearSequenceSelection() }
        selectedItemID = itemID
        deleteSelection()
    }

    func copyTransformed(_ operation: ClipboardTransformationOperation, itemID: String) {
        guard !isSessionSecuritySuspended,
              !operation.requiresCleanURLFeature || isCleanURLFeatureEnabled,
              let item = rawItemsByID[itemID],
              let token = beginTrackedAction()
        else { return }
        if operation.requiresCleanURLFeature {
            activeCleanURLActionSerial = token.serial
        }
        let task = Task { [weak self] in
            guard let self else { return }
            defer { self.finishTrackedAction(token) }
            do {
                guard self.isTrackedActionCurrent(token) else { return }
                let transformed = try await self.transformationService.transform([item], using: operation)
                guard self.isTrackedActionCurrent(token),
                      !operation.requiresCleanURLFeature || self.isCleanURLFeatureEnabled
                else { return }
                try await self.pasteService.copyGenerated(transformed, asPlainText: true)
                guard self.isTrackedActionCurrent(token),
                      !operation.requiresCleanURLFeature || self.isCleanURLFeatureEnabled
                else { return }
                self.showNotice(.copied)
            } catch {
                guard self.isTrackedActionCurrent(token),
                      !operation.requiresCleanURLFeature || self.isCleanURLFeatureEnabled
                else { return }
                self.showNotice(.actionFailed)
                DisplayPilotLog.clipboard.error("Clipboard shelf transform failed without content disclosure")
            }
        }
        bindActionTask(task, to: token)
    }

    func previewCleanURL(itemID: String) {
        guard !isSessionSecuritySuspended,
              isCleanURLFeatureEnabled,
              let item = rawItemsByID[itemID],
              let urlCleanCoordinator,
              let token = beginTrackedAction()
        else { return }
        activeCleanURLActionSerial = token.serial
        let task = Task { [weak self, weak urlCleanCoordinator] in
            guard let self else { return }
            defer { self.finishTrackedAction(token) }
            guard self.isTrackedActionCurrent(token) else { return }
            if let input = await self.textExtractor.text(from: item) {
                guard self.isTrackedActionCurrent(token), self.isCleanURLFeatureEnabled else { return }
                urlCleanCoordinator?.present(text: input)
            } else {
                guard self.isTrackedActionCurrent(token) else { return }
                self.showNotice(.actionFailed)
            }
        }
        bindActionTask(task, to: token)
    }

    func runCustomScript(_ scriptID: String, itemID: String) {
        guard !isSessionSecuritySuspended,
              let item = rawItemsByID[itemID],
              let script = enabledCustomScripts.first(where: { $0.id == scriptID }),
              let token = beginTrackedAction()
        else { return }
        let task = Task { [weak self] in
            guard let self else { return }
            defer { self.finishTrackedAction(token) }
            do {
                guard self.isTrackedActionCurrent(token) else { return }
                guard let input = await self.textExtractor.text(from: item) else {
                    throw ClipboardCustomScriptError.noText
                }
                guard self.isTrackedActionCurrent(token),
                      self.enabledCustomScripts.contains(where: { $0.id == scriptID })
                else { return }
                let output = try await self.customScriptService.run(script, input: input)
                guard self.isTrackedActionCurrent(token),
                      self.enabledCustomScripts.contains(where: { $0.id == scriptID })
                else { return }
                let generatedItem = self.generatedTextItemFactory.make(
                    text: output,
                    title: script.name,
                    localDevice: self.settingsStore.localDevice
                )
                guard self.isTrackedActionCurrent(token),
                      self.enabledCustomScripts.contains(where: { $0.id == scriptID })
                else { return }
                try await self.pasteService.copyGenerated(generatedItem, asPlainText: true)
                guard self.isTrackedActionCurrent(token),
                      self.enabledCustomScripts.contains(where: { $0.id == scriptID })
                else { return }
                self.showNotice(.copied)
            } catch {
                guard self.isTrackedActionCurrent(token),
                      self.enabledCustomScripts.contains(where: { $0.id == scriptID })
                else { return }
                self.showNotice(.actionFailed)
                DiagnosticsEventStore.shared.recordError(
                    source: "ClipboardScript",
                    message: L10n.string(
                        "clipboard.script.diagnostics.failed",
                        "Ein manuell gestartetes Zwischenablage-Skript ist fehlgeschlagen; Inhalte wurden nicht protokolliert."
                    )
                )
                DisplayPilotLog.clipboard.error("Clipboard custom script failed without content disclosure")
            }
        }
        bindActionTask(task, to: token)
    }

}
