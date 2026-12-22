import Foundation

extension AppVolumeStore {
    /// License/feature access arrives asynchronously at launch and can change
    /// later; re-plan taps immediately instead of waiting for the next event.
    func featureAvailabilityDidChange() {
        objectWillChange.send()
        reconcile()
        AppVolumeStatusItemController.shared?.refresh()
    }

    /// Running apps with their own level or output; untouched apps stay out.
    nonisolated static func plans(for sources: [AudioSourceApp], settings: AppVolumeSettings) -> [AudioRouter.AppPlan] {
        sources.compactMap { source in
            guard let setting = settings.byBundleIdentifier[source.bundleIdentifier], setting.isRemembered
            else { return nil }
            return AudioRouter.AppPlan(
                bundleIdentifier: source.bundleIdentifier,
                processes: source.processObjectIDs,
                gain: setting.isMuted ? 0 : setting.isAdjusted ? AppVolumeLevel.gain(for: setting.level) : 1,
                outputUID: setting.outputDeviceUID,
                adjustsLevel: setting.isAdjusted
            )
        }
    }
}

enum AppVolumeLevel {
    /// Perceptual level to linear gain: the square follows loudness closely,
    /// so equal steps sound equal. 1.5 (boost) is about +7 dB.
    static func gain(for level: Double) -> Float {
        let clamped = min(max(level, 0), AppVolumeSettings.boostedMaximumLevel)
        return Float(clamped * clamped)
    }
}
