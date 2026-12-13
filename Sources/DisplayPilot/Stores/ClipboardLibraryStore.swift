import Combine
import Foundation

enum ClipboardLibraryLoadState: Equatable, Sendable {
    case disabled
    case loading
    case ready
    case empty
    case failed
}

enum ClipboardLibraryNotice: Equatable, Sendable {
    case copied
    case saved
    case assigned(String)
    case deleted
    case transformed
    case sent(String)
    case stackCreated(Int)
    case stackCleared
    case imported(ClipboardLibraryImportResult)
    case exported
    case movedToProtectedArea
    case movedToProtectedAreaAsPlainText
}

@MainActor
final class ClipboardLibraryStore: ObservableObject {
    @Published var loadState: ClipboardLibraryLoadState = .disabled
    @Published var items: [ClipboardShelfPresentationItem] = []
    @Published var collections: [ClipboardCollection] = []
    @Published var smartCollections: [SmartCollectionRule] = []
    @Published var snippets: [ClipboardSnippet] = []
    @Published var sourceApplications: [ClipboardSourceApplication] = []
    @Published var sourceDisplays: [ClipboardSourceContext] = []
    @Published var sourceWorkspaces: [ClipboardSourceContext] = []
    @Published var sourceProjects: [ClipboardSourceContext] = []
    @Published var activeStack: ClipboardStack?
    @Published var pendingSnippetPrompt: ClipboardSnippetPromptRequest?
    @Published var pendingItemName: ClipboardItemNameEditRequest?
    @Published var selection: ClipboardLibrarySelection = .history
    @Published var searchText = ""
    @Published var selectedItemIDs: Set<String> = []
    @Published var errorMessage: String?
    @Published var notice: ClipboardLibraryNotice?
    @Published var isPerformingAction = false

    let settingsStore: DisplayPilotSettingsStore
    let repositoryProvider: ClipboardRepositoryProvider
    let archiveService: any ClipboardLibraryArchiving
    let pasteService: any ClipboardPasting
    let presentationBuilder: ClipboardShelfPresentationBuilder
    let transformationService: any ClipboardTransforming
    let customScriptService: ClipboardCustomScriptService
    let previewService: ClipboardShelfPreviewService
    let generatedTextItemFactory: ClipboardGeneratedTextItemFactory
    let snippetRenderer: any ClipboardSnippetRendering
    let textExtractor: any ClipboardPlainTextExtracting
    let snippetItemFactory: ClipboardSnippetItemFactory
    let sensitiveHistoryScanner: any ClipboardSensitiveHistoryScanning
    let sensitiveVault: any SensitiveClipboardVaultStoring
    let runtimeAccessProvider: DisplayPilotFeatureRuntimeAccessProvider
    var rawItemsByID: [String: ClipboardItem] = [:]
    var loadTask: Task<Void, Never>?
    var contextLoadTask: Task<Void, Never>?
    var repositoryRefreshTask: Task<Void, Never>?
    var searchTask: Task<Void, Never>?
    var noticeTask: Task<Void, Never>?
    var cleanURLActionTask: Task<Void, Never>?
    var featureAvailabilityCancellable: AnyCancellable?
    var generation = 0
    var productivityActionSerial = 0
    var activeProductivityActionSerial: Int?
    var cleanURLActionSerial = 0
    var lastKnownCleanURLRuntimeAccess = false
    var contextLoadGeneration = 0
    var isStarted = false
    var resumesAfterPrivacy = false
    var resumesAfterRuntimeAccess = false
    var isSessionSecuritySuspended = false
    var sessionSecurityCleanupStarted = false
    var sessionSecurityPurgeStarted = false
    var snippetContextsByRequestID: [String: ClipboardSnippetRenderContext] = [:]

    init(
        settingsStore: DisplayPilotSettingsStore,
        repositoryProvider: ClipboardRepositoryProvider,
        archiveService: any ClipboardLibraryArchiving = ClipboardLibraryArchiveFileService(),
        pasteService: any ClipboardPasting = NativeClipboardPasteService(),
        presentationBuilder: ClipboardShelfPresentationBuilder? = nil,
        transformationService: any ClipboardTransforming = ClipboardTransformationService(),
        customScriptService: ClipboardCustomScriptService = ClipboardCustomScriptService(),
        previewService: ClipboardShelfPreviewService = ClipboardShelfPreviewService(),
        generatedTextItemFactory: ClipboardGeneratedTextItemFactory = ClipboardGeneratedTextItemFactory(),
        snippetRenderer: any ClipboardSnippetRendering = ClipboardSnippetTemplateRenderer(),
        textExtractor: any ClipboardPlainTextExtracting = ClipboardPlainTextExtractor(),
        snippetItemFactory: ClipboardSnippetItemFactory = ClipboardSnippetItemFactory(),
        sensitiveHistoryScanner: any ClipboardSensitiveHistoryScanning = ClipboardSensitiveHistoryScanner(),
        sensitiveVault: any SensitiveClipboardVaultStoring = SensitiveClipboardVaultService.shared,
        runtimeAccessProvider: @escaping DisplayPilotFeatureRuntimeAccessProvider = { _ in true }
    ) {
        self.settingsStore = settingsStore
        self.repositoryProvider = repositoryProvider
        self.archiveService = archiveService
        self.pasteService = pasteService
        self.presentationBuilder = presentationBuilder ?? ClipboardShelfPresentationBuilder(
            localDevice: settingsStore.localDevice
        )
        self.transformationService = transformationService
        self.customScriptService = customScriptService
        self.previewService = previewService
        self.generatedTextItemFactory = generatedTextItemFactory
        self.snippetRenderer = snippetRenderer
        self.textExtractor = textExtractor
        self.snippetItemFactory = snippetItemFactory
        self.sensitiveHistoryScanner = sensitiveHistoryScanner
        self.sensitiveVault = sensitiveVault
        self.runtimeAccessProvider = runtimeAccessProvider
        self.lastKnownCleanURLRuntimeAccess = runtimeAccessProvider(.clipboardCleanURL)
        observeFeatureAvailability()
    }

    var selectedItems: [ClipboardShelfPresentationItem] {
        items.filter { selectedItemIDs.contains($0.id) }
    }
    var availableWorkspaceContexts: [ClipboardSourceContext] {
        var values = Dictionary(uniqueKeysWithValues: sourceWorkspaces.map { ($0.id, $0) })
        for profile in settingsStore.settings.workspaceProfiles {
            values[profile.id] = ClipboardSourceContext(id: profile.id, name: profile.name)
        }
        return values.values.sorted {
            let comparison = $0.name.localizedCaseInsensitiveCompare($1.name)
            return comparison == .orderedSame ? $0.id < $1.id : comparison == .orderedAscending
        }
    }

    func start() {
        guard !isSessionSecuritySuspended else { return }
        isStarted = true
        guard isEnabled else {
            clearForDisabledState()
            return
        }
        reload()
    }

    func stop() {
        if !isSessionSecuritySuspended { resumesAfterPrivacy = false }
        resumesAfterRuntimeAccess = false
        isStarted = false
        generation += 1
        invalidateProductivityActions()
        customScriptService.cancelAll()
        contextLoadGeneration += 1
        loadTask?.cancel()
        contextLoadTask?.cancel()
        repositoryRefreshTask?.cancel()
        searchTask?.cancel()
        noticeTask?.cancel()
        loadTask = nil
        contextLoadTask = nil
        repositoryRefreshTask = nil
        searchTask = nil
        noticeTask = nil
        isPerformingAction = false
        rawItemsByID.removeAll(keepingCapacity: false)
        items.removeAll(keepingCapacity: false)
        collections.removeAll(keepingCapacity: false)
        smartCollections.removeAll(keepingCapacity: false)
        snippets.removeAll(keepingCapacity: false)
        sourceApplications.removeAll(keepingCapacity: false)
        sourceDisplays.removeAll(keepingCapacity: false)
        sourceWorkspaces.removeAll(keepingCapacity: false)
        sourceProjects.removeAll(keepingCapacity: false)
        activeStack = nil
        pendingSnippetPrompt = nil
        pendingItemName = nil
        snippetContextsByRequestID.removeAll(keepingCapacity: false)
        selectedItemIDs.removeAll()
        notice = nil
        errorMessage = nil
        loadState = .disabled
    }

    func select(_ value: ClipboardLibrarySelection) {
        guard !isSessionSecuritySuspended else { return }
        selection = value
        selectedItemIDs.removeAll()
        searchTask?.cancel()
        reloadItems()
    }

    func updateSearch(_ value: String) {
        guard !isSessionSecuritySuspended else { return }
        searchText = String(value.prefix(500))
        searchTask?.cancel()
        searchTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(80))
            guard !Task.isCancelled else { return }
            self?.reloadItems()
        }
    }

    func toggleSelection(id: String, extending: Bool) {
        guard !isSessionSecuritySuspended else { return }
        guard rawItemsByID[id] != nil else { return }
        if !extending { selectedItemIDs.removeAll() }
        if selectedItemIDs.contains(id) {
            selectedItemIDs.remove(id)
        } else {
            selectedItemIDs.insert(id)
        }
    }

    func dismissError() { errorMessage = nil }

    func showNotice(_ value: ClipboardLibraryNotice) {
        noticeTask?.cancel()
        notice = value
        noticeTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(3))
            guard !Task.isCancelled else { return }
            self?.notice = nil
        }
    }

    func present(_ error: Error) {
        errorMessage = (error as? ClipboardLibraryError)?.localizedDescription
            ?? L10n.string("clipboard.library.error.generic", "Die Bibliotheksaktion ist fehlgeschlagen.")
        DisplayPilotLog.clipboard.error("Clipboard library action failed without content disclosure")
    }

    func clearForDisabledState() {
        stop()
        collections = []
        smartCollections = []
        snippets = []
        loadState = .disabled
    }
}
