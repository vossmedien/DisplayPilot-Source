import Combine
import Foundation

@MainActor
final class ClipboardShelfStore: ObservableObject {
    @Published var isPresented = false
    @Published var loadState: ClipboardShelfLoadState = .disabled
    @Published var cells: [ClipboardShelfCellModel] = [] {
        didSet { orderedCellIDs = cells.map(\.id) }
    }
    @Published var selectedItemID: String?
    @Published var searchText = ""
    @Published private(set) var searchFocusRequest = 0
    @Published var notice: ClipboardShelfNotice?
    @Published var isPasting = false
    @Published var isPerformingAction = false
    @Published var hotKeyError: String?
    @Published var activeStack: ClipboardStack?
    @Published var scope: ClipboardShelfScope = .history
    @Published var isProtectedVaultUnlocked = false
    @Published var hasProtectedVaultRecords = false
    @Published var protectedVaultError: String?
    @Published var collections: [ClipboardCollection] = []
    @Published var smartCollections: [SmartCollectionRule] = []
    @Published var snippets: [ClipboardSnippet] = []
    @Published var previewedItemID: String?
    @Published var sequenceSelectionItemIDs: [String] = []
    @Published var isSelectingForDeletion = false
    /// A deletion control holds keyboard focus; Space then activates it natively.
    var deletionControlHasFocus = false
    @Published var pendingSnippetPrompt: ClipboardSnippetPromptRequest?
    @Published var pendingItemName: ClipboardItemNameEditRequest?
    @Published var pendingSnippetDraft: ClipboardSnippet?
    @Published private(set) var selectionRevealRequest: ClipboardShelfSelectionRevealRequest?

    let settingsStore: DisplayPilotSettingsStore
    let repositoryProvider: ClipboardRepositoryProvider
    let pasteService: any ClipboardPasting
    let destinationCaptureService: any ClipboardDestinationCapturing
    let previewService: ClipboardShelfPreviewService
    let presentationBuilder: ClipboardShelfPresentationBuilder
    let snippetRenderer: any ClipboardSnippetRendering
    let textExtractor: any ClipboardPlainTextExtracting
    let transformationService: any ClipboardTransforming
    let customScriptService: ClipboardCustomScriptService
    let generatedTextItemFactory: ClipboardGeneratedTextItemFactory
    let sensitiveVault: any SensitiveClipboardVaultStoring
    let snippetItemFactory: ClipboardSnippetItemFactory
    let snippetSearchService: ClipboardSnippetSearchService
    let urlCleanCoordinator: ClipboardURLCleanCoordinator?
    let runtimeAccessProvider: DisplayPilotFeatureRuntimeAccessProvider
    var destination: PasteDestinationContext?
    var baseItems: [ClipboardItem] = []
    var baseSnippets: [ClipboardSnippet] = []
    var baseScope: ClipboardShelfScope = .history
    var rawItemsByID: [String: ClipboardItem] = [:]
    var snippetsByCellID: [String: ClipboardSnippet] = [:]
    var presentationItemsByID: [String: ClipboardShelfPresentationItem] = [:]
    var snippetCommitContexts: [String: ClipboardShelfSnippetCommitContext] = [:]
    var protectedRecords: [SensitiveClipboardVaultRecord] = []
    var protectedRecordsByCellID: [String: SensitiveClipboardVaultRecord] = [:]
    var loadTask: Task<Void, Never>?
    var searchTask: Task<Void, Never>?
    var previewTask: Task<Void, Never>?
    var visiblePreviewTasks: [String: Task<Void, Never>] = [:]
    var noticeTask: Task<Void, Never>?
    var presentationTask: Task<Void, Never>?
    var destinationEnrichmentTask: Task<Void, Never>?
    var protectedVaultLockTask: Task<Void, Never>?
    var protectedVaultRefreshTask: Task<Void, Never>?
    var actionTask: Task<Void, Never>?
    var featureAvailabilityCancellable: AnyCancellable?
    var lastKnownCleanURLRuntimeAccess = false
    private(set) var orderedCellIDs: [String] = []
    var selectionRevealSequence = 0
    var loadGeneration = 0
    var presentationGeneration = 0
    var actionSerial = 0
    var activeActionSerial: Int?
    var activeCleanURLActionSerial: Int?
    var protectedVaultAuthenticationToken: ClipboardShelfActionToken?
    /// A move from ordinary history opened the vault; closing the shelf locks it.
    var openedProtectedVaultForMove = false
    var protectedVaultRefreshGeneration = 0
    var repositoryRevision = 0
    var baseRevision = -1
    var hasExplicitScopeSelection = false
    var isSessionSecuritySuspended = false
    var sessionSecurityCleanupStarted = false
    var sessionSecurityPurgeStarted = false
    var activatesAfterSessionSecurity = false
    var onOpenSettings: (() -> Void)?
    var onSequenceStackActivated: ((ClipboardStack) -> Bool)?
    var onRequestTransientPresentation: (() -> Bool)?
    var onTransientDismissed: (() -> Void)?
    var onProtectedVaultAuthenticationWillBegin: (() -> Void)?
    var onProtectedVaultAuthenticationDidEnd: ((_ restoringPresentation: Bool) -> Bool)?

    init(
        settingsStore: DisplayPilotSettingsStore,
        repositoryProvider: ClipboardRepositoryProvider,
        pasteService: any ClipboardPasting = NativeClipboardPasteService(),
        destinationCaptureService: any ClipboardDestinationCapturing = ClipboardDestinationCaptureService(),
        previewService: ClipboardShelfPreviewService = ClipboardShelfPreviewService(),
        presentationBuilder: ClipboardShelfPresentationBuilder? = nil,
        snippetRenderer: any ClipboardSnippetRendering = ClipboardSnippetTemplateRenderer(),
        textExtractor: any ClipboardPlainTextExtracting = ClipboardPlainTextExtractor(),
        transformationService: any ClipboardTransforming = ClipboardTransformationService(),
        customScriptService: ClipboardCustomScriptService = ClipboardCustomScriptService(),
        generatedTextItemFactory: ClipboardGeneratedTextItemFactory = ClipboardGeneratedTextItemFactory(),
        sensitiveVault: any SensitiveClipboardVaultStoring = SensitiveClipboardVaultService.shared,
        snippetItemFactory: ClipboardSnippetItemFactory = ClipboardSnippetItemFactory(),
        snippetSearchService: ClipboardSnippetSearchService = ClipboardSnippetSearchService(),
        urlCleanCoordinator: ClipboardURLCleanCoordinator? = nil,
        runtimeAccessProvider: @escaping DisplayPilotFeatureRuntimeAccessProvider = { _ in true }
    ) {
        self.settingsStore = settingsStore
        self.repositoryProvider = repositoryProvider
        self.pasteService = pasteService
        self.destinationCaptureService = destinationCaptureService
        self.previewService = previewService
        self.presentationBuilder = presentationBuilder ?? ClipboardShelfPresentationBuilder(
            localDevice: settingsStore.localDevice
        )
        self.snippetRenderer = snippetRenderer
        self.textExtractor = textExtractor
        self.transformationService = transformationService
        self.customScriptService = customScriptService
        self.generatedTextItemFactory = generatedTextItemFactory
        self.sensitiveVault = sensitiveVault
        self.snippetItemFactory = snippetItemFactory
        self.snippetSearchService = snippetSearchService
        self.urlCleanCoordinator = urlCleanCoordinator
        self.runtimeAccessProvider = runtimeAccessProvider
        self.lastKnownCleanURLRuntimeAccess = runtimeAccessProvider(.clipboardCleanURL)
        observeFeatureAvailability()
    }

    var settings: ClipboardSettings { settingsStore.settings.clipboard }

    func requestSearchFocus() {
        searchFocusRequest &+= 1
    }

    var selectedItem: ClipboardItem? { selectedItemID.flatMap { rawItemsByID[$0] } }
    var selectedSnippet: ClipboardSnippet? { selectedItemID.flatMap { snippetsByCellID[$0] } }
    var selectedProtectedRecord: SensitiveClipboardVaultRecord? {
        selectedItemID.flatMap { protectedRecordsByCellID[$0] }
    }
    var selectedCell: ClipboardShelfCellModel? { cells.first { $0.id == selectedItemID } }
    var previewedCell: ClipboardShelfCellModel? { cells.first { $0.id == previewedItemID } }
    var isStackMode: Bool { scope == .stack }
    func clearSensitiveCache() {
        cancelProtectedVaultRefresh()
        presentationGeneration += 1
        presentationTask?.cancel()
        presentationTask = nil
        destinationEnrichmentTask?.cancel()
        destinationEnrichmentTask = nil
        loadGeneration += 1
        loadTask?.cancel()
        searchTask?.cancel()
        previewTask?.cancel()
        visiblePreviewTasks.values.forEach { $0.cancel() }
        visiblePreviewTasks.removeAll(keepingCapacity: false)
        baseItems.removeAll(keepingCapacity: false)
        baseSnippets.removeAll(keepingCapacity: false)
        baseScope = .history
        baseRevision = -1
        rawItemsByID.removeAll(keepingCapacity: false)
        snippetsByCellID.removeAll(keepingCapacity: false)
        presentationItemsByID.removeAll(keepingCapacity: false)
        protectedRecordsByCellID.removeAll(keepingCapacity: false)
        protectedRecords.removeAll(keepingCapacity: false)
        snippetCommitContexts.removeAll(keepingCapacity: false)
        cells.removeAll(keepingCapacity: false)
        selectedItemID = nil
        selectionRevealRequest = nil
        previewedItemID = nil
        sequenceSelectionItemIDs = []
        activeStack = nil
        scope = .history
        collections = []
        smartCollections = []
        snippets = []
        pendingSnippetPrompt = nil
        pendingItemName = nil
        pendingSnippetDraft = nil
        isProtectedVaultUnlocked = false
        hasProtectedVaultRecords = false
        protectedVaultError = nil
        hasExplicitScopeSelection = false
        loadState = settings.canAccessHistory ? .empty : .disabled
        Task { await previewService.clear() }
    }

    func openSettings() {
        hide()
        onOpenSettings?()
    }

    func requestSelectionReveal(_ itemID: String) {
        selectionRevealSequence &+= 1
        selectionRevealRequest = ClipboardShelfSelectionRevealRequest(
            itemID: itemID,
            sequence: selectionRevealSequence
        )
    }

    func repositoryDidChange() {
        guard !isSessionSecuritySuspended else { return }
        repositoryRevision += 1
        if isPresented {
            Task { [weak self] in
                guard let self else { return }
                await self.refreshShelfMetadata(selectsStack: false)
                self.load(query: self.searchText, isWarmUp: false)
            }
            return
        }
        guard !isPresented, presentationTask == nil else { return }
        loadGeneration += 1
        loadTask?.cancel()
        loadTask = nil
        previewTask?.cancel()
        visiblePreviewTasks.values.forEach { $0.cancel() }
        visiblePreviewTasks.removeAll(keepingCapacity: false)
        baseItems.removeAll(keepingCapacity: false)
        baseSnippets.removeAll(keepingCapacity: false)
        baseRevision = -1
        rawItemsByID.removeAll(keepingCapacity: false)
        snippetsByCellID.removeAll(keepingCapacity: false)
        presentationItemsByID.removeAll(keepingCapacity: false)
        cells.removeAll(keepingCapacity: false)
        selectedItemID = nil
        selectionRevealRequest = nil
        previewedItemID = nil
        sequenceSelectionItemIDs = []
        Task { await previewService.clear() }
    }

}
