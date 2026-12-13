import Foundation

@MainActor
extension AppDelegate {
    func performClipboardHygieneAssessmentForUIQA() async {
        guard InternalRuntimeAccessPolicy.allows(),
              let uiQAMode = container.uiQAMode
        else { return }
        do {
            _ = try await uiQAMode.performClipboardHygieneAssessment(
                coordinator: container.clipboardAutoClearCoordinator,
                repositoryProvider: container.clipboardRepositoryProvider,
                vault: container.clipboardShelfStore.sensitiveVault
            )
            container.clipboardShelfStore.protectedVaultDidChange()
            if requireCommercialProductAccess() {
                container.clipboardShelfStore.present()
            }
        } catch {
            logger.error("Internal clipboard hygiene assessment failed without content details")
        }
    }
}
