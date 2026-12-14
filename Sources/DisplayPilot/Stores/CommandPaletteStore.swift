import AppKit
import Combine
import Foundation

@MainActor
final class CommandPaletteStore: ObservableObject {
    @Published var query = "" {
        didSet { scheduleSearch() }
    }
    @Published var commands: [DisplayPilotCommand] = []
    @Published private(set) var pendingConfirmation: DisplayPilotCommand?
    @Published private(set) var lastResult: DisplayPilotActionResult?
    @Published var isSearching = false

    let settingsStore: DisplayPilotSettingsStore
    let runtime: DisplayPilotActionRuntime
    let providers: [any DisplayPilotCommandProviding]
    var searchTask: Task<Void, Never>?
    var providerSearchTasks: [Task<Void, Never>] = []
    var providerSearchGeneration: UUID?
    var providerResults: [String: [DisplayPilotCommand]] = [:]
    var pendingProviderIDs: Set<String> = []
    var targetApplication: DisplayPilotCommandApplicationContext?
    var isActive = false
    var loadsContextualProviders = true

    init(
        settingsStore: DisplayPilotSettingsStore = .shared,
        runtime: DisplayPilotActionRuntime = .shared,
        providers: [any DisplayPilotCommandProviding]? = nil
    ) {
        self.settingsStore = settingsStore
        self.runtime = runtime
        self.providers = providers ?? [
            DisplayPilotCoreCommandProvider(runtime: runtime),
            DisplayPilotCalculatorCommandProvider(),
            AppVolumeCommandProvider(),
            DisplayPilotSpotlightCommandProvider(),
            DisplayPilotApplicationMenuCommandProvider()
        ]
    }

    deinit {
        searchTask?.cancel()
        providerSearchTasks.forEach { $0.cancel() }
    }

    var visibleCommands: [DisplayPilotCommand] {
        let needle = query.foldedForPalette
        let filtered = needle.isEmpty ? commands : commands.filter { command in
            needle.split(separator: " ").allSatisfy { token in
                command.searchableText.contains(token) || command.searchableText.fuzzyWordContains(String(token))
            }
        }
        return filtered.sorted { rank($0, query: needle) < rank($1, query: needle) }
    }

    var favoriteIDs: Set<String> {
        Set(settingsStore.settings.commandPalette.favoriteCommandIDs)
    }

    var favoriteCommands: [DisplayPilotCommand] {
        let commandByID = Dictionary(uniqueKeysWithValues: commands.map { ($0.id, $0) })
        return settingsStore.settings.commandPalette.favoriteCommandIDs.compactMap { commandByID[$0] }
    }

    func activate(
        targetApplication: NSRunningApplication?,
        loadsContextualProviders: Bool = true
    ) {
        self.loadsContextualProviders = loadsContextualProviders
        self.targetApplication = DisplayPilotCommandApplicationContext(targetApplication)
        let context = DisplayPilotCommandSearchContext(
            query: "",
            targetApplication: self.targetApplication
        )
        commands = providers.flatMap { $0.immediateCommands(for: context) ?? [] }
        isActive = true
        query = ""
        if loadsContextualProviders {
            scheduleSearch(immediate: true)
        } else {
            isSearching = false
        }
    }

    func deactivate() {
        isActive = false
        cancelPendingSearch()
        targetApplication = nil
        loadsContextualProviders = true
        commands = []
        pendingConfirmation = nil
        lastResult = nil
        isSearching = false
        if !query.isEmpty { query = "" }
    }

    func refresh() {
        guard isActive else { return }
        lastResult = nil
        pendingConfirmation = nil
        let context = DisplayPilotCommandSearchContext(
            query: query,
            targetApplication: targetApplication
        )
        commands = providers.flatMap { $0.immediateCommands(for: context) ?? [] }
        if loadsContextualProviders {
            scheduleSearch(immediate: true)
        } else {
            isSearching = false
        }
    }

    @discardableResult
    func execute(_ command: DisplayPilotCommand, confirmed: Bool = false) -> Bool {
        guard command.availability.isExecutable else {
            lastResult = .failure(command.availability.message
                ?? L10n.string("commandPalette.command.unavailable", "Dieser Befehl ist derzeit nicht verfügbar."))
            return false
        }
        if command.confirmationMessage != nil, !confirmed {
            pendingConfirmation = command
            return false
        }
        pendingConfirmation = nil
        if case .snapFocusedWindow = command.request {
            Task { @MainActor [self] in
                let result = await runtime.executeAwaitingCompletion(command.request)
                lastResult = result
                if result.succeeded { recordUse(command.id) }
            }
            return true
        }
        let result = runtime.execute(command.request)
        lastResult = result
        guard result.succeeded else { return false }
        recordUse(command.id)
        return true
    }

    @discardableResult
    func confirmPendingCommand() -> Bool {
        guard let command = pendingConfirmation else { return false }
        return execute(command, confirmed: true)
    }

    func cancelConfirmation() {
        pendingConfirmation = nil
    }

    func toggleFavorite(_ commandID: String) {
        settingsStore.updateCommandPaletteSettings { settings in
            if let index = settings.favoriteCommandIDs.firstIndex(of: commandID) {
                settings.favoriteCommandIDs.remove(at: index)
            } else {
                settings.favoriteCommandIDs.insert(commandID, at: 0)
            }
        }
        objectWillChange.send()
    }

    func resetRankingData() {
        settingsStore.updateCommandPaletteSettings { $0.recentEntries = [] }
        lastResult = .success(L10n.string(
            "commandPalette.ranking.resetDone",
            "Lokale Nutzungszähler wurden zurückgesetzt. Favoriten bleiben erhalten."
        ))
        objectWillChange.send()
    }

}
