import AppKit
import Foundation

extension AppDelegate {
    func startClipboardMCPProcess() {
        NSApp.setActivationPolicy(.prohibited)
        let policy = ClipboardMCPAccessPolicy()
        do {
            let repository = try container.clipboardRepositoryProvider.repository()
            Task { @MainActor in
                await ClipboardMCPServer(
                    repository: repository,
                    accessAllowed: { @MainActor in policy.isAllowed() }
                ).run()
                exit(EXIT_SUCCESS)
            }
        } catch {
            exit(EXIT_FAILURE)
        }
    }
}
