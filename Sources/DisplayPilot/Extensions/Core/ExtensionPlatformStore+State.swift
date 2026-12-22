import Foundation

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
        await lifecycle.reconcile(settings: settings ?? settingsStore.settings.extensions)
        guard runtimePublicationIsCurrent(generation, lifecycle: lifecycle) else { return }
        await publishRuntimeState(generation: generation, lifecycle: lifecycle)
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
