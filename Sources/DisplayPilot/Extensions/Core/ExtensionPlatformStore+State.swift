import Foundation
import LicenseCore

@MainActor
extension ExtensionPlatformStore {
    func replaceColorLibrary(recent: [SavedColor], palettes: [ColorPalette]) {
        recentColors = recent
        colorPalettes = palettes
    }

    func reconcile(settings: ExtensionPlatformSettings? = nil) async {
        guard isStarted, wantsToRun, !isStopping, !isSessionSecuritySuspended,
              let lifecycle else { return }
        runtimeGeneration &+= 1
        let generation = runtimeGeneration
        await lifecycle.reconcile(settings: effectiveRuntimeSettings(settings: settings))
        guard runtimePublicationIsCurrent(generation, lifecycle: lifecycle) else { return }
        await publishRuntimeState(generation: generation, lifecycle: lifecycle)
    }

    func effectiveRuntimeSettings(settings: ExtensionPlatformSettings? = nil) -> ExtensionPlatformSettings {
        var runtimeSettings = settings ?? settingsStore.settings.extensions
        for descriptor in descriptors where !ExtensionProductAccessPolicy.allowsBackgroundRuntime(
            extensionID: descriptor.id,
            productAccessProvider: productAccessProvider
        ) {
            var state = runtimeSettings.state(for: descriptor.id)
            state.isEnabled = false
            runtimeSettings.statesByExtensionID[descriptor.id.rawValue] = state
        }
        for descriptor in descriptors where !featureAccessProvider(descriptor) {
            var state = runtimeSettings.state(for: descriptor.id)
            state.isEnabled = false
            runtimeSettings.statesByExtensionID[descriptor.id.rawValue] = state
        }
        return runtimeSettings
    }

    func publishRuntimeState(generation: UInt64, lifecycle: ExtensionLifecycleManager) async {
        let nextStates = await lifecycle.runtimeStates()
        guard runtimePublicationIsCurrent(generation, lifecycle: lifecycle) else { return }
        let finderIsArmed = await lifecycle.finderCutPasteIsArmed()
        guard runtimePublicationIsCurrent(generation, lifecycle: lifecycle) else { return }
        runtimeStates = nextStates
        finderCutPasteIsArmed = finderIsArmed
        if runtimeStates[.colorSampler] != .active {
            recentColors.removeAll()
            colorPalettes.removeAll()
        }
        configureHotKeys(reservedShortcuts: reservedShortcuts)
        if runtimeStates[.colorSampler] == .active ||
            runtimeStates[.screenTextCapture] == .active ||
            runtimeStates[.screenRecorder] == .active ||
            runtimeStates[.screenshotClipper] == .active {
            selectionPanelCache.prewarm()
        }
    }

    func refreshFinderCutPasteActivity() async {
        guard let lifecycle else { return }
        let generation = runtimeGeneration
        let finderIsArmed = await lifecycle.finderCutPasteIsArmed()
        guard runtimePublicationIsCurrent(generation, lifecycle: lifecycle) else { return }
        finderCutPasteIsArmed = finderIsArmed
    }

    func runtimePublicationIsCurrent(
        _ generation: UInt64,
        lifecycle owner: ExtensionLifecycleManager
    ) -> Bool {
        guard let lifecycle else { return false }
        return generation == runtimeGeneration && lifecycle === owner
            && isStarted && wantsToRun && !isStopping && !isSessionSecuritySuspended
            && !Task.isCancelled
    }
}
