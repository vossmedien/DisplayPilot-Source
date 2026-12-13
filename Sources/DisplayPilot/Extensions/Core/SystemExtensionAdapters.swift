import Foundation
@preconcurrency import AVFoundation
@preconcurrency import Speech

struct SystemExtensionPermissionResolver: ExtensionPermissionResolving {
    let checker: any PermissionChecking

    init(checker: any PermissionChecking = SystemPermissionChecker()) {
        self.checker = checker
    }

    func missingPermissions(_ permissions: Set<PermissionKind>) async -> Set<PermissionKind> {
        Set(permissions.filter { permission in
            switch permission {
            case .accessibility:
                !checker.isAccessibilityTrusted(prompt: false)
            case .inputMonitoring:
                !checker.isInputMonitoringTrusted(prompt: false)
            case .screenRecording:
                !checker.isScreenRecordingTrusted(prompt: false)
            case .microphone:
                AVCaptureDevice.authorizationStatus(for: .audio) != .authorized
            case .camera:
                AVCaptureDevice.authorizationStatus(for: .video) != .authorized
            case .speechRecognition:
                SFSpeechRecognizer.authorizationStatus() != .authorized
            case .loginItems, .localNetwork:
                false
            }
        })
    }
}

struct TransientExtensionOverlayPresenter: ExtensionOverlayPresenting {
    private let request: @MainActor @Sendable (TransientOverlayID) -> Bool
    private let dismissed: @MainActor @Sendable (TransientOverlayID) -> Void

    @MainActor
    init(coordinator: TransientOverlayCoordinator) {
        request = { [weak coordinator] id in
            coordinator?.requestPresentation(
                of: id,
                restoresPreviousOnDismiss: id == .extension(.screenshotClipper)
            ) ?? false
        }
        dismissed = { [weak coordinator] id in
            coordinator?.didDismiss(id)
        }
    }

    func requestPresentation(extensionID: DisplayPilotExtensionID) async -> Bool {
        await request(.extension(extensionID))
    }

    func didDismiss(extensionID: DisplayPilotExtensionID) async {
        await dismissed(.extension(extensionID))
    }
}
