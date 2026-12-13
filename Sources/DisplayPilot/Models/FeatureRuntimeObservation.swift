import Foundation

/// A local snapshot supplied by the resource owner. Missing observations are
/// deliberately different from an observed idle state; catalog metadata is
/// never a substitute for observing work or resources.
struct FeatureRuntimeObservation: Equatable, Sendable {
    var state: DisplayPilotFeatureRuntimeDisplayState
    var resources: Set<DisplayPilotFeatureRuntimeResource>? = nil
    var issue: String? = nil
}

extension AlwaysAwakeStore {
    var featureRuntimeObservation: FeatureRuntimeObservation {
        FeatureRuntimeObservation(
            state: isEnabled ? .active : lastError == nil ? .onDemand : .blocked,
            resources: service.isActive ? [.powerAssertion] : [],
            issue: lastError
        )
    }
}

extension ClipboardCaptureStore {
    var featureRuntimeObservation: FeatureRuntimeObservation {
        switch state {
        case .disabled: FeatureRuntimeObservation(state: .onDemand)
        case .starting: FeatureRuntimeObservation(state: .starting)
        case .monitoring: FeatureRuntimeObservation(state: .background)
        case .failed:
            FeatureRuntimeObservation(
                state: .blocked,
                issue: L10n.string("clipboard.state.failed", "Start fehlgeschlagen")
            )
        }
    }
}

extension RecorderWorkspaceStore {
    var featureRuntimeObservation: FeatureRuntimeObservation {
        switch sessionState {
        case .recording: FeatureRuntimeObservation(state: .active)
        case .paused: FeatureRuntimeObservation(state: .paused)
        case .countingDown: FeatureRuntimeObservation(state: .starting)
        case .finalizing: FeatureRuntimeObservation(state: .background)
        case .failed(let message), .recoverable(let message):
            FeatureRuntimeObservation(state: .blocked, issue: message)
        case .idle, .ready, .selectingSource: FeatureRuntimeObservation(state: .onDemand)
        }
    }
}

@MainActor
extension FeatureRuntimeObservation {
    static func snapshot(
        alwaysAwake: AlwaysAwakeStore,
        clipboard: ClipboardCaptureStore,
        extensions: ExtensionPlatformStore,
        privacyGuard: PrivacyGuardStore,
        adaptiveDisplay: AdaptiveDisplayStore,
        systemHealth: SystemHealthStore
    ) -> [DisplayPilotFeatureID: FeatureRuntimeObservation] {
        var result: [DisplayPilotFeatureID: FeatureRuntimeObservation] = [
            .alwaysAwake: alwaysAwake.featureRuntimeObservation,
            .clipboardHistory: clipboard.featureRuntimeObservation,
            .privacyGuard: FeatureRuntimeObservation(state: privacyGuard.isPresentationModeActive ? .active : .onDemand),
            .adaptiveDisplay: FeatureRuntimeObservation(
                state: adaptiveDisplay.isApplying ? .active : adaptiveDisplay.lastError != nil ? .blocked :
                    adaptiveDisplay.settings.isPaused ? .paused : .enabled,
                issue: adaptiveDisplay.lastError
            ),
            DisplayPilotFeatureID(rawValue: DisplayPilotExtensionID.screenRecorder.rawValue):
                extensions.screenRecorderController.store.featureRuntimeObservation
        ]
        // Demand records requested work, not successful native observation.
        // Keep activity neutral and resource ownership unknown without that signal.
        result[.systemHealth] = FeatureRuntimeObservation(
            state: systemHealth.activeDemand.isEmpty ? .onDemand : .enabled
        )
        let screenshotID = DisplayPilotFeatureID(rawValue: DisplayPilotExtensionID.screenshotClipper.rawValue)
        switch extensions.screenshotShortcutOverrideState {
        case .active:
            result[screenshotID] = FeatureRuntimeObservation(state: .background, resources: [.eventTap])
        case .missingPermissions(let permissions):
            result[screenshotID] = FeatureRuntimeObservation(
                state: .blocked,
                issue: ScreenshotShortcutOverrideError.permissionsRequired(permissions).localizedDescription
            )
        case .failed:
            result[screenshotID] = FeatureRuntimeObservation(
                state: .blocked,
                issue: ScreenshotShortcutOverrideError.eventTapUnavailable.localizedDescription
            )
        case .inactive: break
        }
        return result
    }
}
