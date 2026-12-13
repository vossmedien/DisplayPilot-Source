import Combine
@preconcurrency import AVFoundation
import Foundation
import ServiceManagement
@preconcurrency import Speech

@MainActor
final class PermissionStore: ObservableObject {
    @Published private(set) var items: [PermissionItem] = []
    @Published private(set) var lastError: String?

    private let checker: PermissionChecking
    private let settingsOpener: any PermissionSettingsOpening
    private let minimumRefreshInterval: TimeInterval
    private let monotonicNow: @Sendable () -> TimeInterval
    private var lastRefreshAt: TimeInterval?
    private var lastLocalNetworkConfigured: Bool?

    init(
        checker: PermissionChecking = SystemPermissionChecker(),
        settingsOpener: any PermissionSettingsOpening = SystemPermissionSettingsOpener(),
        inputSwitchStore: InputSwitchStore? = nil,
        minimumRefreshInterval: TimeInterval = 3,
        monotonicNow: @escaping @Sendable () -> TimeInterval = ContinuousSecondsClock.makeNow()
    ) {
        self.checker = checker
        self.settingsOpener = settingsOpener
        self.minimumRefreshInterval = max(0, minimumRefreshInterval)
        self.monotonicNow = monotonicNow
        if let inputSwitchStore {
            refresh(inputSwitchStore: inputSwitchStore)
        }
    }

    func refresh(inputSwitchStore: InputSwitchStore = .shared, force: Bool = false) {
        let isLocalNetworkConfigured = !inputSwitchStore.lgHost
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .isEmpty
        let currentTime = monotonicNow()
        if !force,
           let lastRefreshAt,
           lastLocalNetworkConfigured == isLocalNetworkConfigured,
           currentTime >= lastRefreshAt,
           currentTime - lastRefreshAt < minimumRefreshInterval {
            return
        }

        items = PermissionKind.allCases.map { item(for: $0, inputSwitchStore: inputSwitchStore) }
        lastRefreshAt = currentTime
        lastLocalNetworkConfigured = isLocalNetworkConfigured
    }

    func request(_ kind: PermissionKind, inputSwitchStore: InputSwitchStore = .shared) {
        lastError = nil

        switch kind {
        case .accessibility:
            requestPromptablePermission(
                kind,
                isGranted: { checker.isAccessibilityTrusted(prompt: $0) }
            )
        case .inputMonitoring:
            requestPromptablePermission(
                kind,
                isGranted: { checker.isInputMonitoringTrusted(prompt: $0) }
            )
        case .screenRecording:
            requestPromptablePermission(
                kind,
                isGranted: { checker.isScreenRecordingTrusted(prompt: $0) }
            )
        case .microphone:
            // Consent stays scoped to deliberately enabling the Recorder
            // microphone track. The global center may only open its pane.
            openSettings(for: kind)
        case .camera:
            // Consent stays scoped to deliberately enabling the Recorder
            // camera track. The global center may only open its pane.
            openSettings(for: kind)
        case .speechRecognition:
            requestSpeechPermission(kind, inputSwitchStore: inputSwitchStore)
            return
        case .loginItems, .localNetwork:
            openSettings(for: kind)
        }

        refresh(inputSwitchStore: inputSwitchStore, force: true)
    }

    func openSettings(for kind: PermissionKind) {
        settingsOpener.openSettings(for: kind)
    }

    private func requestPromptablePermission(
        _ kind: PermissionKind,
        isGranted: (_ prompts: Bool) -> Bool
    ) {
        if isGranted(false) {
            openSettings(for: kind)
            return
        }

        let grantedAfterPrompt = isGranted(true)
        if !grantedAfterPrompt {
            openSettings(for: kind)
        }
    }

    private func item(for kind: PermissionKind, inputSwitchStore: InputSwitchStore) -> PermissionItem {
        switch kind {
        case .accessibility:
            let trusted = checker.isAccessibilityTrusted(prompt: false)
            return PermissionItem(
                kind: kind,
                state: trusted ? .granted : .missing,
                technicalDetail: trusted
                    ? L10n.string("permission.accessibility.ready", "AXIsProcessTrusted meldet Zugriff.")
                    : L10n.string("permission.accessibility.missing", "AXIsProcessTrusted meldet keinen Zugriff.")
            )

        case .inputMonitoring:
            let trusted = checker.isInputMonitoringTrusted(prompt: false)
            return PermissionItem(
                kind: kind,
                state: trusted ? .granted : .missing,
                technicalDetail: trusted
                    ? L10n.string("permission.inputMonitoring.ready", "CGPreflightListenEventAccess meldet Zugriff.")
                    : L10n.string("permission.inputMonitoring.missing", "CGPreflightListenEventAccess meldet keinen Zugriff.")
            )

        case .screenRecording:
            let trusted = checker.isScreenRecordingTrusted(prompt: false)
            return PermissionItem(
                kind: kind,
                state: trusted ? .granted : .missing,
                technicalDetail: trusted
                    ? L10n.string("permission.screenRecording.ready", "CGPreflightScreenCaptureAccess meldet Zugriff.")
                    : L10n.string("permission.screenRecording.missing", "CGPreflightScreenCaptureAccess meldet keinen Zugriff.")
            )

        case .microphone:
            return mediaPermissionItem(
                kind: kind,
                status: AVCaptureDevice.authorizationStatus(for: .audio),
                granted: L10n.string("permission.microphone.ready", "AVFoundation meldet Mikrofonzugriff."),
                missing: L10n.string("permission.microphone.missing", "AVFoundation meldet keinen Mikrofonzugriff.")
            )

        case .camera:
            return mediaPermissionItem(
                kind: kind,
                status: AVCaptureDevice.authorizationStatus(for: .video),
                granted: L10n.string("permission.camera.ready", "AVFoundation meldet Kamerazugriff."),
                missing: L10n.string("permission.camera.missing", "AVFoundation meldet keinen Kamerazugriff.")
            )

        case .speechRecognition:
            let status = SFSpeechRecognizer.authorizationStatus()
            let state: PermissionGrantState = switch status {
            case .authorized: .granted
            case .notDetermined: .needsApproval
            case .denied: .missing
            case .restricted: .systemManaged
            @unknown default: .unknown
            }
            return PermissionItem(
                kind: kind,
                state: state,
                technicalDetail: state == .granted
                    ? L10n.string("permission.speechRecognition.ready", "Speech meldet Zugriff.")
                    : L10n.string("permission.speechRecognition.missing", "Speech meldet keinen Zugriff.")
            )

        case .loginItems:
            return loginItemPermission(kind: kind)

        case .localNetwork:
            let isConfigured = !inputSwitchStore.lgHost.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            return PermissionItem(
                kind: kind,
                state: .systemManaged,
                technicalDetail: isConfigured
                    ? L10n.string(
                        "permission.localNetwork.configured",
                        "LG Host ist konfiguriert. macOS verwaltet Local-Network-Zugriff pro App, stellt DisplayPilot aber keinen zuverlässig direkt auslesbaren Status bereit."
                    )
                    : L10n.string(
                        "permission.localNetwork.notConfigured",
                        "macOS fragt Local-Network-Zugriff beim ersten Discovery-, Pairing- oder webOS-Netzwerkzugriff ab. Der Status wird danach in den Systemeinstellungen verwaltet."
                    )
            )
        }
    }

}
