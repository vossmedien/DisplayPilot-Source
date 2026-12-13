import AppKit
import ApplicationServices
import Combine
import Foundation

@MainActor
final class SmartPasteCoordinator: ObservableObject {
    @Published var isPresented = false
    @Published var preview: SmartPastePreview?
    @Published var isProcessing = false
    @Published var error: String?
    @Published var lastMessage: String?
    @Published var selectedFormat: SmartPasteFormat = .automatic
    @Published var hasAcknowledgedTerminalRisk = false

    let settingsStore: DisplayPilotSettingsStore
    let privacyGuardStore: PrivacyGuardStore
    let destinationCapture: ClipboardDestinationCaptureService
    let permissionChecker: any PermissionChecking
    let targetInspector: any SmartPasteTargetInspecting
    let pasteboard: SmartPastePasteboardTransaction
    let transformationService: ClipboardTransformationService
    let modelTransformer: FoundationModelSmartPasteTransformer
    let textExtractor = ClipboardPlainTextExtractor()
    let secretDetector: ClipboardSecretDetector
    let destinationRestorer: any ClipboardDestinationRestoring
    let shortcutPoster: any ClipboardPasteShortcutPosting
    let featureRuntimeAccessProvider: ClipboardFeatureRuntimeAccessProvider
    var preparationTask: Task<Void, Never>?
    var destinationRefreshTask: Task<Void, Never>?
    var pendingRestore: SmartPastePasteboardRestoreLease?
    var rememberedDestination: PasteDestinationContext?
    var rememberedTargetContext: SmartPasteTargetContext?
    var rememberedAt: Date?
    var sourceItems: [ClipboardItem] = []
    var sourceText = ""
    var sourceFormat = "Plain Text"
    var targetContext: SmartPasteTargetContext?
    var snapshot: SmartPastePasteboardSnapshot?
    var cancellables = Set<AnyCancellable>()
    var isSessionSecuritySuspended = false
    var resumesAfterSessionSecurity = false

    init(
        settingsStore: DisplayPilotSettingsStore,
        privacyGuardStore: PrivacyGuardStore,
        permissionChecker: any PermissionChecking = SystemPermissionChecker(),
        pasteboard: SmartPastePasteboardTransaction = SmartPastePasteboardTransaction(),
        transformationService: ClipboardTransformationService = ClipboardTransformationService(),
        modelTransformer: FoundationModelSmartPasteTransformer = FoundationModelSmartPasteTransformer(),
        secretDetector: ClipboardSecretDetector = ClipboardSecretDetector(),
        destinationRestorer: any ClipboardDestinationRestoring = NativeClipboardDestinationRestorer(),
        shortcutPoster: any ClipboardPasteShortcutPosting = NativePasteShortcutPoster(),
        featureRuntimeAccessProvider: @escaping ClipboardFeatureRuntimeAccessProvider = { _ in true }
    ) {
        self.settingsStore = settingsStore
        self.privacyGuardStore = privacyGuardStore
        self.permissionChecker = permissionChecker
        destinationCapture = ClipboardDestinationCaptureService(permissionChecker: permissionChecker)
        targetInspector = SmartPasteTargetInspector(permissionChecker: permissionChecker)
        self.pasteboard = pasteboard
        self.transformationService = transformationService
        self.modelTransformer = modelTransformer
        self.secretDetector = secretDetector
        self.destinationRestorer = destinationRestorer
        self.shortcutPoster = shortcutPoster
        self.featureRuntimeAccessProvider = featureRuntimeAccessProvider
    }

    deinit {
        preparationTask?.cancel()
        destinationRefreshTask?.cancel()
    }

    @discardableResult
    func present(format requestedFormat: SmartPasteFormat = .automatic) -> Bool {
        guard !isSessionSecuritySuspended else { return false }
        preparationTask?.cancel()
        restorePendingPasteboardIfNeeded()
        error = nil
        lastMessage = nil
        preview = nil
        hasAcknowledgedTerminalRisk = false

        let settings = settingsStore.settings.clipboard.smartPaste
        guard settings.isEnabled else { return fail(.disabled) }
        guard isFormatAvailable(requestedFormat) else { return fail(.cleanURLUnavailable) }
        guard !privacyGuardStore.isPresentationModeActive else { return fail(.presentationModeActive) }
        guard let destination = destinationForPresentation() else { return fail(.unsafeTarget) }

        let context: SmartPasteTargetContext
        do {
            let currentIsDestination = NSWorkspace.shared.frontmostApplication?.processIdentifier == destination.processIdentifier
            DisplayPilotLog.clipboard.info(
                "Smart Paste preparing destination bundle=\(destination.bundleIdentifier ?? "<unknown>", privacy: .public) current=\(currentIsDestination, privacy: .public) remembered=\(self.rememberedTargetContext != nil, privacy: .public)"
            )
            if currentIsDestination {
                context = try targetInspector.inspect(destination, requiresFrontmost: true)
            } else {
                guard activateDestinationForInspection(destination) else {
                    throw SmartPasteError.destinationChanged
                }
                if let inspected = try? targetInspector.inspect(destination, requiresFrontmost: false) {
                    context = inspected
                } else if let rememberedTargetContext,
                          rememberedTargetContext.destination.processIdentifier == destination.processIdentifier {
                    context = rememberedTargetContext
                } else {
                    throw SmartPasteError.unsafeTarget
                }
            }
            let rule = settingsStore.settings.clipboard.appRule(for: context.bundleIdentifier)
            guard rule?.allowsSmartPaste ?? true else { return fail(.applicationBlocked) }
            guard rule?.neverProcessesSmartPaste != true else { return fail(.processingDisabled) }
            snapshot = try pasteboard.snapshot()
            let source = try pasteboard.sourceItems(maximumBytes: settings.maximumInputBytes)
            sourceItems = source.items
            sourceText = source.sourceText
            sourceFormat = source.sourceFormat
            targetContext = context
            let configured = rule?.smartPasteDefaultFormat ?? .automatic
            selectedFormat = requestedFormat == .automatic ? configured : requestedFormat
            if selectedFormat == .automatic { selectedFormat = suggestedFormat(for: context.kind, text: sourceText) }
            if !isFormatAvailable(selectedFormat) {
                guard requestedFormat == .automatic else { return fail(.cleanURLUnavailable) }
                selectedFormat = suggestedFormat(for: context.kind, text: sourceText)
            }
        } catch let smartPasteError as SmartPasteError {
            return fail(smartPasteError)
        } catch {
            return fail(.unsafeTarget)
        }

        isProcessing = true
        isPresented = true
        preparationTask = Task { @MainActor [weak self] in
            guard let self, var context = self.targetContext else { return }
            context.destination = await self.destinationCapture.enrichDestination(context.destination)
            self.targetContext = context
            await self.refreshPreview()
        }
        return true
    }

    func selectFormat(_ format: SmartPasteFormat) {
        guard !isSessionSecuritySuspended else { return }
        let resolvedFormat = format == .automatic
            ? suggestedFormat(for: targetContext?.kind ?? .other, text: sourceText)
            : format
        guard isFormatAvailable(resolvedFormat) else {
            error = SmartPasteError.cleanURLUnavailable.localizedDescription
            return
        }
        selectedFormat = resolvedFormat
        hasAcknowledgedTerminalRisk = false
        preparationTask?.cancel()
        preparationTask = Task { @MainActor [weak self] in await self?.refreshPreview() }
    }

    func cancel() {
        preparationTask?.cancel()
        preparationTask = nil
        restorePendingPasteboardIfNeeded()
        isPresented = false
        isProcessing = false
        preview = nil
        sourceItems = []
        sourceText = ""
        targetContext = nil
        snapshot = nil
        hasAcknowledgedTerminalRisk = false
    }

}
