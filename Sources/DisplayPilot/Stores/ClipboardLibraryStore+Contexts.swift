import Foundation

@MainActor
extension ClipboardLibraryStore {
    func repositoryDidChange(reloadingMetadata: Bool = false) {
        guard isStarted, isEnabled, !isSessionSecuritySuspended else { return }
        repositoryRefreshTask?.cancel()
        repositoryRefreshTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(120))
            guard !Task.isCancelled, let self, self.isStarted, self.isEnabled else { return }
            if reloadingMetadata {
                // Remote sync can add, edit, reorder, or remove collections,
                // smart collections, and snippets. Reloading only the current
                // item query leaves the visible sidebar stale even though the
                // repository already contains the remote metadata.
                self.reload()
                self.repositoryRefreshTask = nil
                return
            }
            self.reloadItems()
            try? await Task.sleep(for: .milliseconds(600))
            guard !Task.isCancelled, self.isStarted, self.isEnabled else { return }
            guard let repository = try? self.repositoryProvider.repository() else { return }
            self.reloadSourceContexts(repository: repository)
        }
    }

    func reloadSourceContexts(repository: any ClipboardRepositoryAccess) {
        contextLoadGeneration += 1
        let currentGeneration = contextLoadGeneration
        contextLoadTask?.cancel()
        contextLoadTask = Task { [weak self] in
            do {
                let contextItems = try await repository.search(ClipboardSearchQuery(limit: 500))
                guard !Task.isCancelled,
                      let self,
                      currentGeneration == self.contextLoadGeneration
                else { return }
                self.replaceSourceContexts(from: contextItems)
                self.validateContextSelection()
            } catch {
                guard !Task.isCancelled else { return }
                DisplayPilotLog.clipboard.error("Clipboard context facets failed without sensitive details")
            }
        }
    }

    func mergeSourceContexts(from items: [ClipboardItem]) {
        mergeSourceApplications(from: items)
        sourceDisplays = mergedContexts(
            existing: sourceDisplays,
            values: items.compactMap { sourceContext(id: $0.source.displayIdentifier, name: $0.source.displayName) }
        )
        sourceWorkspaces = mergedContexts(
            existing: sourceWorkspaces,
            values: items.compactMap { sourceContext(id: $0.source.workspaceIdentifier, name: $0.source.workspaceName) }
        )
        sourceProjects = mergedContexts(
            existing: sourceProjects,
            values: items.compactMap { sourceContext(id: $0.source.projectIdentifier, name: $0.source.projectName) }
        )
    }

    private func replaceSourceContexts(from items: [ClipboardItem]) {
        sourceApplications.removeAll(keepingCapacity: true)
        sourceDisplays.removeAll(keepingCapacity: true)
        sourceWorkspaces.removeAll(keepingCapacity: true)
        sourceProjects.removeAll(keepingCapacity: true)
        mergeSourceContexts(from: items)
    }

    private func validateContextSelection() {
        switch selection {
        case .sourceApplication(let id) where !sourceApplications.contains(where: { $0.id == id }):
            select(.history)
        case .display(let id) where !sourceDisplays.contains(where: { $0.id == id }):
            select(.history)
        case .workspace(let id) where !availableWorkspaceContexts.contains(where: { $0.id == id }):
            select(.history)
        case .project(let id) where !sourceProjects.contains(where: { $0.id == id }):
            select(.history)
        default:
            break
        }
    }

    private func mergeSourceApplications(from items: [ClipboardItem]) {
        var values = Dictionary(uniqueKeysWithValues: sourceApplications.map { ($0.bundleIdentifier, $0) })
        for item in items {
            guard let bundleIdentifier = item.source.bundleIdentifier?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !bundleIdentifier.isEmpty
            else { continue }
            let applicationName = item.source.applicationName?.trimmingCharacters(in: .whitespacesAndNewlines)
            let name = applicationName.flatMap { $0.isEmpty ? nil : $0 } ?? bundleIdentifier
            values[bundleIdentifier] = ClipboardSourceApplication(bundleIdentifier: bundleIdentifier, name: name)
        }
        sourceApplications = values.values.sorted {
            let comparison = $0.name.localizedCaseInsensitiveCompare($1.name)
            return comparison == .orderedSame
                ? $0.bundleIdentifier < $1.bundleIdentifier
                : comparison == .orderedAscending
        }
    }

    private func sourceContext(id: String?, name: String?) -> ClipboardSourceContext? {
        guard let identifier = id?.trimmingCharacters(in: .whitespacesAndNewlines),
              !identifier.isEmpty
        else { return nil }
        let normalizedName = name?.trimmingCharacters(in: .whitespacesAndNewlines)
        return ClipboardSourceContext(
            id: identifier,
            name: normalizedName.flatMap { $0.isEmpty ? nil : $0 } ?? identifier
        )
    }

    private func mergedContexts(
        existing: [ClipboardSourceContext],
        values: [ClipboardSourceContext]
    ) -> [ClipboardSourceContext] {
        var result = Dictionary(uniqueKeysWithValues: existing.map { ($0.id, $0) })
        values.forEach { result[$0.id] = $0 }
        return result.values.sorted {
            let comparison = $0.name.localizedCaseInsensitiveCompare($1.name)
            return comparison == .orderedSame ? $0.id < $1.id : comparison == .orderedAscending
        }
    }
}
