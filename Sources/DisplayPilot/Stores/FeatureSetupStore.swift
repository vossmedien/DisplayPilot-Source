import Foundation

@MainActor
final class FeatureSetupStore: ObservableObject {
    @Published var draft: FeatureSetupDraft
    @Published var lastError: String?
    @Published var selectionNotice: String?
    let settingsStore: DisplayPilotSettingsStore
    private(set) var didFinish = false

    init(settingsStore: DisplayPilotSettingsStore) {
        self.settingsStore = settingsStore
        draft = FeatureSetupDraft(settings: settingsStore.settings)
    }

    var canFinish: Bool {
        draft.consentIsComplete
    }

    func select(_ enabled: Bool, descriptor: DisplayPilotFeatureDescriptor) {
        let before = draft.selectedIDs
        draft.select(enabled, descriptor: descriptor)
        let indirectChanges = before.symmetricDifference(draft.selectedIDs).subtracting([descriptor.id])
        let names = FeatureSetupDraft.descriptors.filter { indirectChanges.contains($0.id) }
            .map(\.title).joined(separator: ", ")
        selectionNotice = names.isEmpty ? nil : L10n.format(
            enabled ? "onboarding.dependencies.added" : "onboarding.dependencies.removed",
            enabled ? "Benötigte Grundlagen mit ausgewählt: %@" : "Abhängige Funktionen mit abgewählt: %@", names
        )
        lastError = nil
    }

    func move(to page: FeatureSetupPage) {
        draft.page = page
        selectionNotice = nil
    }

    func saveForLater() {
        guard !didFinish else { return }
        settingsStore.saveFeatureSetupDraft(draft)
    }

    func skip() {
        settingsStore.skipFeatureSetup()
        didFinish = true
    }

    func finish() -> Bool {
        guard settingsStore.completeFeatureSetup(draft) else {
            lastError = L10n.string("onboarding.error.commit", "Die Auswahl konnte nicht übernommen werden. Prüfe die Einwilligungen.")
            return false
        }
        didFinish = true
        return true
    }
}
