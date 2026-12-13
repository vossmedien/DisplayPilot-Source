import Foundation

@MainActor
extension ClipboardShelfStore {
    func saveCollection(_ collection: ClipboardCollection) async {
        guard let token = beginTrackedAction() else { return }
        let task = Task { [weak self] in
            guard let self else { return }
            defer { self.finishTrackedAction(token) }
            do {
                guard self.isTrackedActionCurrent(token) else { return }
                let repository = try self.repositoryProvider.repository()
                try await repository.prepare()
                guard self.isTrackedActionCurrent(token) else { return }
                try await repository.saveCollection(collection)
                guard self.isTrackedActionCurrent(token) else { return }
                await self.refreshShelfMetadata(selectsStack: false)
                guard self.isTrackedActionCurrent(token) else { return }
                NotificationCenter.default.post(name: .displayPilotClipboardLibraryDidChange, object: nil)
                self.showNotice(.organizationUpdated)
            } catch {
                guard self.isTrackedActionCurrent(token) else { return }
                self.showNotice(.actionFailed)
                DisplayPilotLog.clipboard.error("Clipboard shelf collection save failed without content disclosure")
            }
        }
        bindActionTask(task, to: token)
        await task.value
    }

    func deleteCollection(_ collection: ClipboardCollection) async {
        guard let token = beginTrackedAction() else { return }
        let task = Task { [weak self] in
            guard let self else { return }
            defer { self.finishTrackedAction(token) }
            do {
                guard self.isTrackedActionCurrent(token) else { return }
                let repository = try self.repositoryProvider.repository()
                try await repository.prepare()
                guard self.isTrackedActionCurrent(token) else { return }
                try await repository.deleteCollection(id: collection.id)
                guard self.isTrackedActionCurrent(token) else { return }
                if self.scope == .collection(collection.id) { self.scope = .history }
                await self.refreshShelfMetadata(selectsStack: false)
                guard self.isTrackedActionCurrent(token) else { return }
                self.load(query: self.searchText, isWarmUp: false)
                NotificationCenter.default.post(name: .displayPilotClipboardLibraryDidChange, object: nil)
                self.showNotice(.organizationUpdated)
            } catch {
                guard self.isTrackedActionCurrent(token) else { return }
                self.showNotice(.actionFailed)
                DisplayPilotLog.clipboard.error("Clipboard shelf collection delete failed without content disclosure")
            }
        }
        bindActionTask(task, to: token)
        await task.value
    }
}
