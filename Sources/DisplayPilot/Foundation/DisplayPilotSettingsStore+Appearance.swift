import Foundation

@MainActor
extension DisplayPilotSettingsStore {
    func setAppearance(_ appearance: AppAppearance) {
        mutateSettings { $0.appearance = appearance }
        persist()
    }

    func setFeatureCenterTextSize(_ size: FeatureCenterTextSize) {
        guard settings.featureCenterTextSize != size else { return }
        mutateSettings { $0.featureCenterTextSize = size }
        persist()
    }
}
