import AppKit
import Foundation

extension WindowLayoutStore {
    func prepareFocusedApplication(_ application: NSRunningApplication?) {
        guard let application,
              application.processIdentifier != ProcessInfo.processInfo.processIdentifier
        else {
            clearFocusedApplication()
            return
        }

        service.prepareFocusedApplication(processIdentifier: application.processIdentifier)
        guard service.focusedWindowFrame() != nil else {
            focusedApplicationName = nil
            focusedApplicationBundleIdentifier = nil
            focusedWindowSpaceItems = []
            return
        }
        focusedApplicationName = application.localizedName
        focusedApplicationBundleIdentifier = application.bundleIdentifier
        refreshFocusedWindowSpaceItems()
    }

    func focusedWindowFrame() -> CGRect? {
        service.focusedWindowFrame()
    }

    func clearFocusedApplication() {
        focusedSpaceRefreshTask?.cancel()
        focusedApplicationName = nil
        focusedApplicationBundleIdentifier = nil
        focusedWindowSpaceItems = []
        service.prepareFocusedApplication(processIdentifier: nil)
    }

    func refreshFocusedWindowSpaceItems() {
        focusedWindowSpaceItems = service.focusedWindowSpaceTargets()
    }

    func markFocusedWindowSpaceAndRefresh(_ reference: WindowSpaceReference) {
        focusedWindowSpaceItems = focusedWindowSpaceItems.map { item in
            WindowSpaceTransferItem(
                reference: item.reference,
                title: item.title,
                isSelected: item.reference.stableIdentifier == reference.stableIdentifier
            )
        }

        focusedSpaceRefreshTask?.cancel()
        focusedSpaceRefreshTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled else {
                return
            }
            self?.refreshFocusedWindowSpaceItems()
        }
    }

    func performFocusedAction(_ operation: @escaping @MainActor () async -> Bool) async -> Bool {
        guard !Task.isCancelled, !isWorking, focusedActionTask == nil else { return false }
        let generation = layoutRestoreGeneration
        beginWork()
        let task = Task { @MainActor in
            guard !Task.isCancelled, self.canPerformWindowManagementActions else { return false }
            return await operation()
        }
        focusedActionTask = task
        let result = await withTaskCancellationHandler {
            await task.value
        } onCancel: { task.cancel() }
        guard generation == layoutRestoreGeneration else { return false }
        focusedActionTask = nil
        isWorking = false
        refreshUndoState()
        return result && !Task.isCancelled && canPerformWindowManagementActions
    }
}
