import AppKit
import Foundation

extension AppDelegate {
    func startClipboardMCPProcess() {
        NSApp.setActivationPolicy(.prohibited)
        let policy = ClipboardMCPAccessPolicy()
        do {
            let repository = try container.clipboardRepositoryProvider.repository()
            let commercialStore = container.commercialStateStore
            Task { @MainActor in
                await commercialStore.bootstrap()
                await ClipboardMCPServer(
                    repository: repository,
                    accessAllowed: { @MainActor in
                        guard commercialStore.allowsApplicationRuntime,
                              commercialStore.allowsProductActions
                        else { return false }
                        return policy.isAllowed { descriptor in
                            commercialStore.featureAccessState(for: descriptor).isAllowed
                        }
                    }
                ).run()
                exit(EXIT_SUCCESS)
            }
        } catch {
            exit(EXIT_FAILURE)
        }
    }
}
