import Foundation

@MainActor
extension MenuBarControlStore {
    var hasRuntimeAccess: Bool {
        !isSessionSecuritySuspended && runtimeAccessProvider()
    }

    func start() {
        guard hasRuntimeAccess else {
            suspendForRuntimeAccess()
            return
        }
        displays = screenService.currentDisplays()
        if configuration.isEnabled {
            refresh()
        } else {
            onRuntimeStateChanged?()
        }
    }

    func refresh() {
        guard hasRuntimeAccess else {
            suspendForRuntimeAccess()
            return
        }
        refreshGeneration &+= 1
        let generation = refreshGeneration
        refreshTask?.cancel()
        isRefreshing = true
        lastError = nil
        displays = screenService.currentDisplays()
        refreshTask = Task { [weak self, itemService] in
            do {
                let discoveredItems = try await itemService.discoverItems()
                guard !Task.isCancelled,
                      let self,
                      self.refreshGeneration == generation,
                      self.hasRuntimeAccess
                else { return }
                self.items = discoveredItems
                self.removeStaleIcons()
                self.finishRefresh()
            } catch is CancellationError {
                return
            } catch {
                guard !Task.isCancelled,
                      let self,
                      self.refreshGeneration == generation,
                      self.hasRuntimeAccess
                else { return }
                self.items = []
                self.lastError = PrivacyRedactor.redactSensitiveText(error.localizedDescription)
                self.finishRefresh()
            }
        }
    }

    func suspendForRuntimeAccess() {
        refreshGeneration &+= 1
        refreshTask?.cancel()
        refreshTask = nil
        isRefreshing = false
        items = []
        iconCache.removeAll()
    }

    func beginSessionSecuritySuspension() {
        isSessionSecuritySuspended = true
        suspendForRuntimeAccess()
    }

    func resumeAfterSessionSecurity() {
        isSessionSecuritySuspended = false
    }

    private func finishRefresh() {
        isRefreshing = false
        refreshTask = nil
        onRuntimeStateChanged?()
    }
}
