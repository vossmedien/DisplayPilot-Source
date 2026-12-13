@preconcurrency import AVFoundation
import Foundation
import ServiceManagement
@preconcurrency import Speech

@MainActor
extension PermissionStore {
    func requestSpeechPermission(
        _ kind: PermissionKind,
        inputSwitchStore: InputSwitchStore
    ) {
        guard SFSpeechRecognizer.authorizationStatus() == .notDetermined else {
            openSettings(for: kind)
            refresh(inputSwitchStore: inputSwitchStore)
            return
        }
        Task { @MainActor [weak self] in
            guard let self else { return }
            let status = await withCheckedContinuation { continuation in
                SFSpeechRecognizer.requestAuthorization { continuation.resume(returning: $0) }
            }
            if status != .authorized { openSettings(for: kind) }
            refresh(inputSwitchStore: inputSwitchStore)
        }
    }

    func mediaPermissionItem(
        kind: PermissionKind,
        status: AVAuthorizationStatus,
        granted: String,
        missing: String
    ) -> PermissionItem {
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
            technicalDetail: state == .granted ? granted : missing
        )
    }

    func loginItemPermission(kind: PermissionKind) -> PermissionItem {
        switch SMAppService.mainApp.status {
        case .enabled:
            return PermissionItem(
                kind: kind,
                state: .granted,
                technicalDetail: L10n.string("permission.loginItems.enabled", "SMAppService meldet enabled.")
            )
        case .requiresApproval:
            return PermissionItem(
                kind: kind,
                state: .needsApproval,
                technicalDetail: L10n.string("permission.loginItems.needsApproval", "SMAppService benötigt eine Bestätigung in den Login-Objekten.")
            )
        case .notRegistered:
            return PermissionItem(
                kind: kind,
                state: .missing,
                technicalDetail: L10n.string("permission.loginItems.notRegistered", "SMAppService meldet notRegistered.")
            )
        case .notFound:
            return PermissionItem(
                kind: kind,
                state: .missing,
                technicalDetail: L10n.string("permission.loginItems.notFound", "SMAppService findet die installierte App nicht.")
            )
        @unknown default:
            return PermissionItem(
                kind: kind,
                state: .unknown,
                technicalDetail: L10n.string("permission.loginItems.unknown", "SMAppService meldet einen unbekannten Status.")
            )
        }
    }
}
