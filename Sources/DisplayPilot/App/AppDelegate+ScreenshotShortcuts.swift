import AppKit
import Foundation

extension AppDelegate {
    func configureScreenshotShortcutOverride(retryAttempt: Int = 0) {
        stopScreenshotShortcutOverride()
        guard !foregroundPause.blocksShortcuts else { return }

        let screenshotState = container.settingsStore.settings.extensions.state(for: .screenshotClipper)
        let configuration = ScreenshotClipperConfiguration(configuration: screenshotState.configuration)
        if let reason = ScreenshotShortcutOverrideSkipReason.evaluate(
            replacesSystemShortcuts: configuration.replacesSystemScreenshotShortcuts,
            extensionEnabled: { isExtensionFeatureEnabled(.screenshotClipper) },
            sessionAllowed: { allowsSessionSensitiveActions },
            productAccess: { requireCommercialProductAccess(presentLicense: false) }
        ) {
            DisplayPilotLog.hotKey.info(
                "macOS screenshot shortcut override skipped: \(reason.rawValue, privacy: .public)"
            )
            scheduleScreenshotShortcutOverrideRetry(after: reason, attempt: retryAttempt)
            return
        }

        let service = ScreenshotShortcutOverrideService { [weak self] action in
            self?.handleScreenshotShortcutOverride(action)
        }
        do {
            try service.start()
            screenshotShortcutOverrideService = service
            container.extensionPlatformStore.replaceScreenshotShortcutOverrideState(.active)
        } catch ScreenshotShortcutOverrideError.permissionsRequired(let missing) {
            let names = missing.map(\.rawValue).sorted().joined(separator: ",")
            DisplayPilotLog.hotKey.error(
                "macOS screenshot shortcut override waits for \(names, privacy: .public)"
            )
            container.extensionPlatformStore.replaceScreenshotShortcutOverrideState(.missingPermissions(missing))
        } catch {
            container.extensionPlatformStore.replaceScreenshotShortcutOverrideState(.failed)
            DisplayPilotLog.hotKey.error("macOS screenshot shortcut override failed without sensitive details")
        }
    }

    /// Unlock and wake resume the hot keys before the extension runtime and
    /// commercial state settle, so a transient refusal is retried a few times
    /// instead of leaving the shortcuts with macOS until the next activation.
    private func scheduleScreenshotShortcutOverrideRetry(
        after reason: ScreenshotShortcutOverrideSkipReason,
        attempt: Int
    ) {
        guard reason.isTransient, attempt < ScreenshotShortcutOverrideSkipReason.retryDelays.count else { return }
        let delay = ScreenshotShortcutOverrideSkipReason.retryDelays[attempt]
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
            guard let self, screenshotShortcutOverrideService == nil else { return }
            configureScreenshotShortcutOverride(retryAttempt: attempt + 1)
        }
    }

    func stopScreenshotShortcutOverride() {
        screenshotShortcutOverrideService?.stop()
        screenshotShortcutOverrideService = nil
        container.extensionPlatformStore.replaceScreenshotShortcutOverrideState(.inactive)
    }

    private func handleScreenshotShortcutOverride(_ action: ScreenshotShortcutOverrideAction) {
        guard container.extensionPlatformStore.screenshotShortcutOverrideState == .active,
              allowsSessionSensitiveActions,
              isExtensionFeatureEnabled(.screenshotClipper),
              requireCommercialProductAccess(presentLicense: false)
        else { return }

        let privacySettings = container.privacyGuardStore.settings
        if privacySettings.isEnabled,
           privacySettings.presentation.isActive(),
           privacySettings.presentation.suppressesCaptureOverlays {
            NSSound.beep()
            return
        }

        Task { @MainActor [weak self] in
            guard let self else { return }
            let extensionStore = container.extensionPlatformStore
            await extensionStore.start(reservedShortcuts: extensionReservedShortcuts())
            switch action {
            case .activeDisplay, .region:
                extensionStore.execute(
                    extensionID: .screenshotClipper,
                    commandID: .captureScreenshot,
                    source: .hotKey,
                    payload: ["captureRequest": .string(action.rawValue)]
                )
            case .captureHub:
                if isExtensionFeatureEnabled(.screenRecorder) {
                    extensionStore.execute(
                        extensionID: .screenRecorder,
                        commandID: .openRecorder,
                        source: .hotKey
                    )
                } else {
                    extensionStore.execute(
                        extensionID: .screenshotClipper,
                        commandID: .captureScreenshot,
                        source: .hotKey
                    )
                }
            }
        }
    }
}

enum ScreenshotShortcutOverrideSkipReason: String, Equatable {
    case disabledInSettings
    case extensionUnavailable
    case sessionLocked
    case productAccessPending

    static let retryDelays: [TimeInterval] = [2, 8, 30]

    /// Settings are the user's choice and a locked session resumes the hot
    /// keys itself; the runtime and license checks can clear on their own
    /// shortly after unlock, wake or launch.
    var isTransient: Bool { self == .extensionUnavailable || self == .productAccessPending }

    @MainActor
    static func evaluate(
        replacesSystemShortcuts: Bool,
        extensionEnabled: () -> Bool,
        sessionAllowed: () -> Bool,
        productAccess: () -> Bool
    ) -> ScreenshotShortcutOverrideSkipReason? {
        guard replacesSystemShortcuts else { return .disabledInSettings }
        guard sessionAllowed() else { return .sessionLocked }
        guard productAccess() else { return .productAccessPending }
        guard extensionEnabled() else { return .extensionUnavailable }
        return nil
    }
}
