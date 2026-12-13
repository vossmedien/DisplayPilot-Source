import AppKit
import Foundation
import RecorderCore

extension AppDelegate {
    func handleLaunchArguments(arguments: [String] = ProcessInfo.processInfo.arguments) {
        guard let request = DisplayPilotLaunchRequest.parse(arguments: arguments) else { return }

        if request == .windowSwitcher {
            guard requireCommercialProductAccess(), isCoreFeatureEnabled(.windowSwitcher) else { return }
            // The explicit diagnostic/deep-link route does not consume global
            // keyboard events. Keeping it available is essential for inspecting
            // the switcher and its permission guidance when the event tap itself
            // is unavailable or blocked by Secure Input.
            container.windowSwitcherStore.begin(requiresInputMonitoring: false)
            return
        }

        Task { @MainActor in
            await Task.yield()
            if let uiQAMode = container.uiQAMode {
                do {
                    try await uiQAMode.seedIfNeeded(
                        repositoryProvider: container.clipboardRepositoryProvider
                    )
                    container.clipboardLibraryStore.repositoryDidChange()
                    container.clipboardShelfStore.repositoryDidChange()
                    container.clipboardShelfStore.protectedVaultDidChange()
                } catch {
                    logger.error("Internal UI QA fixture seeding failed without sensitive details")
                    return
                }
            }
            switch request {
            case .settings(let section):
                container.settingsWindowController.show(section: section)
            case .popover:
                guard requireCommercialProductAccess() else { return }
                await showPopoverWhenReady()
            case .windowSwitcher:
                break
            case .clipboardShelf:
                guard requireCommercialProductAccess(), isCoreFeatureEnabled(.clipboardShelf) else { return }
                container.clipboardShelfStore.present()
            case .commandPalette:
                guard requireCommercialProductAccess(), isCoreFeatureEnabled(.commandPalette) else { return }
                commandPalettePanelController?.show()
                if InternalRuntimeAccessPolicy.allows(),
                   let value = arguments.first(where: { $0.hasPrefix("--ui-qa-command-query=") }) {
                    container.commandPaletteStore.query = String(
                        value.dropFirst("--ui-qa-command-query=".count)
                    )
                }
            case .cleanURL:
                guard InternalRuntimeAccessPolicy.allows(),
                      requireCommercialProductAccess(),
                      isCoreFeatureEnabled(.clipboardCleanURL)
                else { return }
                _ = container.clipboardURLCleanCoordinator.presentCurrentClipboard()
            case .quickPanel:
                guard InternalRuntimeAccessPolicy.allows(),
                      requireCommercialProductAccess(),
                      isCoreFeatureEnabled(.quickPanel)
                else { return }
                quickPanelController?.show()
            case .clipboardHygieneAssessmentQA:
                await performClipboardHygieneAssessmentForUIQA()
            case .screenshotEditorQA:
                guard InternalRuntimeAccessPolicy.allows(),
                      let uiQAMode = container.uiQAMode,
                      requireCommercialProductAccess()
                else { return }
                do {
                    let image = try uiQAMode.makeScreenshotEditorImage()
                    _ = try await container.extensionPlatformStore.screenshotSessionController
                        .presentEditorForUIQA(image: image)
                } catch {
                    logger.error("Internal screenshot editor UI QA failed without sensitive details")
                }
            case .recorderLibraryQA,
                 .recorderSetupQA,
                 .recorderEditorQA,
                 .recorderTranscriptQA,
                 .recorderExportQA,
                 .recorderHubQA:
                guard InternalRuntimeAccessPolicy.allows(),
                      container.uiQAMode != nil,
                      requireCommercialProductAccess()
                else { return }
                let controller = container.extensionPlatformStore.screenRecorderController
                await controller.store.loadProjectsAndRecovery()
                await controller.store.openSelectedProject()
                let section: RecorderWorkspaceSection = switch request {
                case .recorderLibraryQA: .library
                case .recorderSetupQA: .record
                case .recorderEditorQA: .editor
                case .recorderTranscriptQA: .transcript
                case .recorderExportQA: .export
                case .recorderHubQA: .hub
                default: .library
                }
                // Keep the deterministic fixture range attached to project
                // loads. The window's SwiftUI tasks and extension startup can
                // still finish a later library reload after this launch task.
                controller.store.editorStore.configureTimelineSelectionForUIQA(
                    maximumDurationMs: 3_000
                )
                controller.show(section: section)
                await controller.store.openSelectedProject(forceReload: true)
            case .windowTabSeedQA(let bundleIdentifier):
                guard InternalRuntimeAccessPolicy.allows(),
                      let uiQAMode = container.uiQAMode
                else { return }
                await performWindowTabSeedForUIQA(
                    bundleIdentifier: bundleIdentifier,
                    mode: uiQAMode
                )
            case .windowTabNextQA(let groupID):
                guard InternalRuntimeAccessPolicy.allows(),
                      let uiQAMode = container.uiQAMode
                else { return }
                await performWindowTabNextForUIQA(groupID: groupID, mode: uiQAMode)
            case .windowTabLayoutRoundtripQA(let groupID):
                guard InternalRuntimeAccessPolicy.allows(),
                      let uiQAMode = container.uiQAMode
                else { return }
                await performWindowTabLayoutRoundtripForUIQA(
                    groupID: groupID,
                    mode: uiQAMode
                )
            case .windowShakeHUDQA(let bundleIdentifier):
                guard InternalRuntimeAccessPolicy.allows(),
                      let uiQAMode = container.uiQAMode
                else { return }
                await performWindowShakeHUDForUIQA(
                    bundleIdentifier: bundleIdentifier,
                    mode: uiQAMode
                )
            case .windowLayoutRestoreQA:
                guard InternalRuntimeAccessPolicy.allows(),
                      let uiQAMode = container.uiQAMode
                else { return }
                await performWindowLayoutRestoreForUIQA(mode: uiQAMode)
            case .shakeReplayQA:
                guard InternalRuntimeAccessPolicy.allows(),
                      let uiQAMode = container.uiQAMode
                else { return }
                await performShakeReplayForUIQA(mode: uiQAMode)
            }
            if container.uiQAMode != nil,
               let processIdentifier = DisplayPilotLaunchRequest
                .screenshotTargetPIDForUIQA(arguments: arguments) {
                container.extensionPlatformStore.screenshotSessionController
                    .prepareTargetApplication(
                        NSRunningApplication(processIdentifier: processIdentifier),
                        isAuthoritative: true
                    )
            }
        }
    }

    private func showPopoverWhenReady() async {
        for _ in 0..<100 {
            guard statusBarController?.isPresentationReady != true else {
                statusBarController?.showPopover()
                return
            }
            try? await Task.sleep(for: .milliseconds(20))
        }
    }
}
