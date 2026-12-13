@preconcurrency import ScreenCaptureKit
import AppKit
import AVFoundation
import Foundation
import LicenseCore
import RecorderAI
import RecorderCapture
import RecorderCore

@MainActor
final class RecorderWorkspaceStore: ObservableObject {
    @Published var selectedSection: RecorderWorkspaceSection = .record
    @Published var sessionState: RecorderSessionState = .idle
    @Published var sourceMode: RecorderSourceMode = .window
    @Published var selectedSource: RecorderSourceSelectionSummary?
    @Published var outputResolution: CaptureOutputResolution = .source
    @Published var frameRate: CaptureFrameRate = .fps30
    @Published var qualityChoice: RecorderCaptureQualityChoice = .balanced
    @Published var customQuality = RecorderCustomQualitySettings()
    @Published var codec: CaptureVideoCodec = .h264
    @Published var capturesSystemAudio = true
    @Published var capturesMicrophone = false
    @Published var capturesCamera = false
    @Published var recordsCursorEvents = false
    @Published var microphoneDeviceID: String?
    @Published var cameraDeviceID: String?
    @Published var microphoneDevices: [RecorderDeviceChoice] = []
    @Published var cameraDevices: [RecorderDeviceChoice] = []
    @Published var microphonePermissionState: PermissionGrantState = .unknown
    @Published var cameraPermissionState: PermissionGrantState = .unknown
    @Published var inputMonitoringPermissionState: PermissionGrantState = .unknown
    @Published var isRequestingMicrophonePermission = false
    @Published var isRequestingCameraPermission = false
    @Published var projects: [RecorderProjectListItem] = []
    @Published var selectedProjectID: UUID? {
        didSet {
            guard selectedProjectID != oldValue else { return }
            projectOpenTask?.cancel()
            projectOpenTask = Task { @MainActor [weak self] in
                await self?.openSelectedProject()
            }
        }
    }
    @Published var metrics = RecorderLiveMetrics()
    @Published var errorMessage: String?
    @Published var statusMessage: String?
    @Published var libraryWarningMessage: String?
    @Published var lifecycleOperation: RecorderLifecycleOperation?
    @Published var isMovingProjectToTrash = false

    let editorStore: RecorderProjectEditorStore
    let previewStore: RecorderPreviewStore
    let exportStore: RecorderExportStore
    let hubStore: RecorderHubStore
    let aiStore: RecorderAIStore
    let productAccessProvider: @MainActor (ProductCapability) -> Bool

    let settingsStore: DisplayPilotSettingsStore
    let selectionCoordinator: ScreenSelectionCoordinator
    let projectLibrary: RecorderProjectLibrary
    let contentPicker = RecorderContentPicker()
    var selectedContentFilter: SCContentFilter?
    var activeSession: RecorderLiveSession?
    var countdownTask: Task<Void, Never>?
    var metricsTask: Task<Void, Never>?
    var projectOpenTask: Task<Void, Never>?
    var preservesCaptureOnTaskCancellation = false
    var mediaPermissionRequestTask: Task<Void, Never>?
    var pendingMediaPermissionRequests: [RecorderMediaPermissionRequestKind] = []
    var hasRequestedRecorderInputMonitoring = false

    init(
        settingsStore: DisplayPilotSettingsStore,
        selectionCoordinator: ScreenSelectionCoordinator,
        projectLibrary: RecorderProjectLibrary = RecorderProjectLibrary(),
        productAccessProvider: @escaping @MainActor (ProductCapability) -> Bool = { _ in true }
    ) {
        self.settingsStore = settingsStore
        self.selectionCoordinator = selectionCoordinator
        self.projectLibrary = projectLibrary
        self.productAccessProvider = productAccessProvider
        editorStore = RecorderProjectEditorStore(
            projectStore: projectLibrary.projectStore,
            productAccessProvider: productAccessProvider
        )
        previewStore = RecorderPreviewStore()
        exportStore = RecorderExportStore()
        hubStore = RecorderHubStore(productAccessProvider: productAccessProvider)
        aiStore = RecorderAIStore(productAccessProvider: productAccessProvider)
        previewStore.bind(to: editorStore)
    }

    var canStart: Bool {
        allows(.createRecording)
            && selectedSource != nil
            && selectedSource?.mode == sourceMode
            && selectedSource?.isStructurallyValid == true
            && optionalMediaPermissionsReady
            && (sessionState == .ready || sessionState == .idle)
    }

    var canPauseOrResumeRecording: Bool {
        lifecycleOperation == nil && (sessionState == .recording || sessionState == .paused)
    }

    var canStopRecording: Bool { canPauseOrResumeRecording }

    var canCancelRecording: Bool {
        lifecycleOperation == nil && sessionState.allowsUserCancellation
    }

    var requiresRecordingDiscardConfirmation: Bool {
        sessionState.requiresDiscardConfirmation
    }

    var selectedProjectRequiresRecoveryReview: Bool {
        selectedProject?.recoveryCheckFailed == true
    }

    var canEditProject: Bool {
        allows(.editProject) && !selectedProjectRequiresRecoveryReview
    }

    var canTranscribeOrAnalyze: Bool {
        allows(.transcribeOrAnalyze) && !selectedProjectRequiresRecoveryReview
    }
    var canUploadToHub: Bool { allows(.uploadToHub) }

    var canMoveProjectToTrash: Bool {
        !sessionState.isCapturing
            && lifecycleOperation == nil
            && !isMovingProjectToTrash
            && !editorStore.isSaving
            && !aiStore.jobState.isRunning
            && !exportStore.preventsProjectSwitch
            && !hubStore.uploadState.isActive
    }

    func allows(_ capability: ProductCapability) -> Bool {
        productAccessProvider(capability)
    }

    func resetForNewRecording() {
        guard !sessionState.isCapturing else { return }
        selectedSource = nil
        selectedContentFilter = nil
        sessionState = .idle
        metrics = RecorderLiveMetrics()
        errorMessage = nil
        statusMessage = nil
        selectedSection = .record
    }

    /// Clears transient success/status copy when the user deliberately changes
    /// workspace context. Capture status remains visible while a session runs.
    func navigate(to section: RecorderWorkspaceSection) {
        if !sessionState.isCapturing {
            statusMessage = nil
        }
        selectedSection = section
    }

    func reconcileSelectedSourceWithMode() {
        guard !sessionState.isCapturing,
              selectedSource?.mode != sourceMode
        else { return }
        selectedSource = nil
        selectedContentFilter = nil
        sessionState = .idle
        errorMessage = nil
        statusMessage = nil
    }

    func selectSource() async {
        guard requireRecordingProductAccess() else { return }
        guard !sessionState.isCapturing else { return }
        sessionState = .selectingSource
        errorMessage = nil
        do {
            switch sourceMode {
            case .window, .display:
                let selection = try await contentPicker.pick(mode: sourceMode)
                selectedContentFilter = selection.filter
                selectedSource = RecorderSourceSelectionSummary(
                    mode: sourceMode,
                    title: selection.summary,
                    displayID: selection.displayID,
                    windowID: selection.windowID,
                    region: nil
                )
            case .region:
                let selection = try await selectionCoordinator.selectRegion()
                let content = try await SCShareableContent.excludingDesktopWindows(
                    false,
                    onScreenWindowsOnly: true
                )
                guard let display = content.displays.first(where: { $0.displayID == selection.displayID }) else {
                    throw RecorderWorkspaceError.sourceUnavailable
                }
                selectedContentFilter = SCContentFilter(
                    display: display,
                    excludingApplications: content.applications.filter { $0.bundleIdentifier == Bundle.main.bundleIdentifier },
                    exceptingWindows: []
                )
                let displayBounds = CGDisplayBounds(selection.displayID)
                let localRect = selection.globalRect.offsetBy(dx: -displayBounds.minX, dy: -displayBounds.minY)
                let scaleX = max(CGFloat(display.width) / max(displayBounds.width, 1), 1)
                let scaleY = max(CGFloat(display.height) / max(displayBounds.height, 1), 1)
                let region = try CapturePixelRect(
                    x: max(0, Int((localRect.origin.x * scaleX).rounded())),
                    y: max(0, Int((localRect.origin.y * scaleY).rounded())),
                    width: max(1, Int((localRect.width * scaleX).rounded())),
                    height: max(1, Int((localRect.height * scaleY).rounded()))
                )
                selectedSource = RecorderSourceSelectionSummary(
                    mode: .region,
                    title: L10n.format(
                        "recorder.source.region.summary",
                        "Bereich %d × %d",
                        region.width,
                        region.height
                    ),
                    displayID: selection.displayID,
                    windowID: nil,
                    region: region
                )
            }
            sessionState = .ready
        } catch ScreenSelectionError.cancelled {
            sessionState = selectedSource == nil ? .idle : .ready
        } catch RecorderContentPickerError.cancelled {
            sessionState = selectedSource == nil ? .idle : .ready
        } catch {
            let message = PrivacyRedactor.redactSensitiveText(error.localizedDescription)
            errorMessage = message
            sessionState = .failed(message: message)
        }
    }

}
