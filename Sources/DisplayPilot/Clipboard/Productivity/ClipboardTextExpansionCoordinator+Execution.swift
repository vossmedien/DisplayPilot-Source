import AppKit
import Foundation

@MainActor
extension ClipboardTextExpansionCoordinator {
    func handle(_ trigger: ClipboardTextExpansionTrigger) {
        expansionTask?.cancel()
        guard let keyboardService,
              let snippet = snippetsByID[trigger.keyword.snippetID],
              frontmostApplicationMatches(trigger.destination)
        else {
            keyboardService?.cancel(trigger)
            return
        }
        let settings = settingsStore.settings.clipboard
        guard !settings.isApplicationExcluded(trigger.destination.bundleIdentifier),
              settings.appRule(for: trigger.destination.bundleIdentifier)?.allowsTextExpansion != false
        else {
            keyboardService.cancel(trigger)
            return
        }

        let context = ClipboardSnippetRenderContext(
            clipboardTexts: clipboardTexts,
            applicationName: trigger.destination.applicationName,
            workspaceName: activeWorkspaceName()
        )
        expansionTask = Task { [weak self] in
            guard let self else { return }
            let isSafe = await self.securityChecker.allowsExpansion(in: trigger.destination)
            guard !Task.isCancelled, isSafe else {
                keyboardService.cancel(trigger)
                return
            }
            let result = await self.renderer.render(template: snippet.template, context: context)
            guard !Task.isCancelled,
                  result.isReady,
                  result.text.utf8.count <= 64 * 1_024,
                  self.frontmostApplicationMatches(trigger.destination),
                  keyboardService.claim(trigger)
            else {
                keyboardService.cancel(trigger)
                return
            }
            defer { keyboardService.finishSynthesis() }
            do {
                try await self.poster.replaceKeyword(
                    trigger.keyword.keyword,
                    with: result.text,
                    cursorOffsetFromEnd: result.cursorOffsetFromEnd,
                    in: trigger.destination
                )
                DisplayPilotLog.clipboard.debug("Clipboard text expansion completed without content disclosure")
            } catch is CancellationError {
                return
            } catch {
                self.lastError = PrivacyRedactor.redactSensitiveText(error.localizedDescription)
                ClipboardDiagnosticsPolicy.record(.textExpansionFailed)
                DisplayPilotLog.clipboard.error("Clipboard text expansion failed without content disclosure")
            }
        }
    }

    func frontmostApplicationMatches(_ destination: ClipboardTextExpansionDestination) -> Bool {
        guard let application = NSWorkspace.shared.frontmostApplication else { return false }
        return application.processIdentifier == destination.processIdentifier
            && application.bundleIdentifier == destination.bundleIdentifier
    }

    private func activeWorkspaceName() -> String? {
        let settings = settingsStore.settings
        guard let id = settings.activeWorkspaceProfileID else { return nil }
        return settings.workspaceProfiles.first { $0.id == id }?.name
    }
}
