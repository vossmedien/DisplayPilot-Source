import AppKit
import Combine
import Foundation


@MainActor
extension CommandPaletteStore {
    func scheduleSearch(immediate: Bool = false) {
        guard isActive, loadsContextualProviders else {
            isSearching = false
            return
        }
        cancelPendingSearch()
        let context = DisplayPilotCommandSearchContext(
            query: query,
            targetApplication: targetApplication
        )
        isSearching = true
        searchTask = Task { @MainActor [weak self] in
            guard let self else { return }
            if !immediate {
                try? await Task.sleep(for: .milliseconds(70))
                guard !Task.isCancelled else { return }
            }
            beginProviderSearch(context: context)
        }
    }

    func beginProviderSearch(context: DisplayPilotCommandSearchContext) {
        guard isActive, loadsContextualProviders else {
            isSearching = false
            return
        }
        let generation = UUID()
        providerSearchGeneration = generation
        providerResults = [:]
        for provider in providers {
            providerResults[provider.id] = provider.immediateCommands(for: context) ?? []
        }
        pendingProviderIDs = Set(providers.map(\.id))
        rebuildCommands()
        guard !pendingProviderIDs.isEmpty else {
            isSearching = false
            return
        }
        providerSearchTasks = providers.map { provider in
            Task { @MainActor [weak self] in
                let provided = await provider.commands(for: context)
                guard !Task.isCancelled else { return }
                self?.acceptProviderResult(
                    provided,
                    providerID: provider.id,
                    generation: generation
                )
            }
        }
    }

    func acceptProviderResult(
        _ provided: [DisplayPilotCommand],
        providerID: String,
        generation: UUID
    ) {
        guard isActive, providerSearchGeneration == generation else { return }
        providerResults[providerID] = provided
        pendingProviderIDs.remove(providerID)
        rebuildCommands()
        isSearching = !pendingProviderIDs.isEmpty
        if pendingProviderIDs.isEmpty {
            providerSearchTasks.removeAll()
            providerSearchGeneration = nil
        }
    }

    func rebuildCommands() {
        var seen = Set<String>()
        commands = providers.flatMap { provider in
            (providerResults[provider.id] ?? []).filter { seen.insert($0.id).inserted }
        }
    }

    func cancelPendingSearch() {
        searchTask?.cancel()
        searchTask = nil
        providerSearchTasks.forEach { $0.cancel() }
        providerSearchTasks.removeAll()
        providerSearchGeneration = nil
        providerResults.removeAll()
        pendingProviderIDs.removeAll()
        providers.forEach { $0.cancel() }
    }

}
