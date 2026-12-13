import Foundation

@MainActor
final class FeatureSetupStore: ObservableObject {
    @Published var draft: FeatureSetupDraft
    @Published var lastError: String?
    @Published var selectionNotice: String?
    let settingsStore: DisplayPilotSettingsStore
    let commercialStore: CommercialStateStore
    private(set) var didFinish = false

    init(settingsStore: DisplayPilotSettingsStore, commercialStore: CommercialStateStore) {
        self.settingsStore = settingsStore
        self.commercialStore = commercialStore
        draft = FeatureSetupDraft(settings: settingsStore.settings)
    }

    var canConfigure: Bool {
        settingsStore.persistentChangesAllowed && commercialStore.allowsApplicationRuntime &&
            commercialStore.allowsProductActions
    }

    var canFinish: Bool {
        canConfigure && draft.consentIsComplete && draft.selectedDescriptors.allSatisfy(permitsFeature)
    }

    func permitsFeature(_ descriptor: DisplayPilotFeatureDescriptor) -> Bool {
        commercialStore.featureAccessState(for: descriptor).isAllowed
    }

    func select(_ enabled: Bool, descriptor: DisplayPilotFeatureDescriptor) {
        guard canConfigure, !enabled || permitsFeature(descriptor) else { return }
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
        guard canConfigure else { return }
        settingsStore.skipFeatureSetup()
        didFinish = true
    }

    func finish() -> Bool {
        guard canConfigure,
              settingsStore.completeFeatureSetup(draft, permitsFeature: permitsFeature)
        else {
            lastError = L10n.string("onboarding.error.commit", "Die Auswahl konnte nicht übernommen werden. Prüfe Einwilligungen und Produktzugriff.")
            return false
        }
        didFinish = true
        return true
    }
}
