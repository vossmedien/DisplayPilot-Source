import AppKit
import Foundation

@MainActor
extension ClipboardTextExpansionCoordinator {
    func apply(_ settings: ClipboardSettings) {
        guard isRunning, !isSuspended else { return }
        guard settings.isTextExpansionEnabled, settings.hasAcceptedPrivacyDisclosure else {
            disableRuntime(state: .disabled, error: nil)
            return
        }
        guard permissionChecker.isAccessibilityTrusted(prompt: false),
              permissionChecker.isInputMonitoringTrusted(prompt: false)
        else {
            disableRuntime(
                state: .missingPermissions,
                error: ClipboardTextExpansionError.permissionsRequired.localizedDescription
            )
            return
        }

        if keyboardService == nil {
            let service = ClipboardTextExpansionKeyboardService(
                permissionChecker: permissionChecker,
                onMatch: { [weak self] trigger in self?.handle(trigger) },
                onFocusMayHaveChanged: { [weak self] in self?.scheduleFocusValidation(after: .milliseconds(40)) }
            )
            do {
                try service.start()
                keyboardService = service
            } catch {
                state = error as? ClipboardTextExpansionError == .permissionsRequired ? .missingPermissions : .failed
                lastError = PrivacyRedactor.redactSensitiveText(error.localizedDescription)
                return
            }
        }
        lastError = nil
        updateActiveApplication()
        reloadSnippetsAndContext()
    }

    func reloadSnippetsAndContext() {
        let settings = settingsStore.settings.clipboard
        guard settings.isTextExpansionEnabled, settings.hasAcceptedPrivacyDisclosure,
              keyboardService != nil, !isSuspended
        else { return }
        reloadGeneration += 1
        let generation = reloadGeneration
        reloadTask?.cancel()
        if snippetsByID.isEmpty { state = .loading }
        do {
            let repository = try repositoryProvider.repository()
            reloadTask = Task { [weak self] in
                guard let self else { return }
                do {
                    try await repository.prepare()
                    async let snippetsRequest = repository.snippets()
                    async let recentRequest = repository.recent(limit: 10, beforeSequence: nil)
                    let (snippets, recent) = try await (snippetsRequest, recentRequest)
                    let texts = await self.extractTexts(from: recent)
                    guard !Task.isCancelled, generation == self.reloadGeneration else { return }
                    let candidateKeywords = snippets.compactMap(ClipboardTextExpansionKeyword.init(snippet:))
                    let keywords = ClipboardTextExpansionKeyword.unambiguous(candidateKeywords)
                    let enabledIDs = Set(keywords.map(\.snippetID))
                    self.snippetsByID = Dictionary(uniqueKeysWithValues: snippets
                        .filter { enabledIDs.contains($0.id) }
                        .map { ($0.id, $0) })
                    self.clipboardTexts = texts
                    self.enabledSnippetCount = keywords.count
                    self.keyboardService?.configure(keywords: keywords)
                    self.state = .ready
                    self.lastError = nil
                } catch is CancellationError {
                    return
                } catch {
                    guard generation == self.reloadGeneration else { return }
                    self.reportLoadFailure()
                }
            }
        } catch {
            reportLoadFailure()
        }
    }

    func scheduleClipboardContextRefresh() {
        guard settingsStore.settings.clipboard.isTextExpansionEnabled, !isSuspended else { return }
        contextTask?.cancel()
        contextTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(80))
            guard !Task.isCancelled, let self,
                  let repository = try? self.repositoryProvider.repository()
            else { return }
            try? await repository.prepare()
            guard let recent = try? await repository.recent(limit: 10, beforeSequence: nil) else { return }
            let texts = await self.extractTexts(from: recent)
            guard !Task.isCancelled else { return }
            self.clipboardTexts = texts
        }
    }

    func updateActiveApplication() {
        guard let keyboardService else { return }
        let settings = settingsStore.settings.clipboard
        guard let application = NSWorkspace.shared.frontmostApplication,
              let bundleIdentifier = application.bundleIdentifier,
              application.processIdentifier != ProcessInfo.processInfo.processIdentifier
        else {
            keyboardService.updateDestination(nil, allowsExpansion: false)
            focusMonitor?.stop()
            return
        }
        let destination = ClipboardTextExpansionDestination(
            processIdentifier: application.processIdentifier,
            bundleIdentifier: bundleIdentifier,
            applicationName: application.localizedName
        )
        let isAllowed = !settings.isApplicationExcluded(bundleIdentifier)
            && settings.appRule(for: bundleIdentifier)?.allowsTextExpansion != false
        keyboardService.updateDestination(destination, allowsExpansion: false)
        guard isAllowed else {
            focusMonitor?.stop()
            return
        }
        if focusMonitor == nil {
            focusMonitor = ClipboardTextExpansionFocusMonitor { [weak self] in
                self?.focusedElementDidChange()
            }
        }
        focusMonitor?.start(processIdentifier: destination.processIdentifier)
        scheduleFocusValidation(after: .zero)
    }

    func focusedElementDidChange() {
        keyboardService?.invalidateFocusedElement()
        scheduleFocusValidation(after: .zero)
    }

    func scheduleFocusValidation(after delay: Duration) {
        keyboardService?.invalidateFocusedElement()
        focusValidationTask?.cancel()
        guard let application = NSWorkspace.shared.frontmostApplication,
              let bundleIdentifier = application.bundleIdentifier,
              application.processIdentifier != ProcessInfo.processInfo.processIdentifier
        else { return }
        let destination = ClipboardTextExpansionDestination(
            processIdentifier: application.processIdentifier,
            bundleIdentifier: bundleIdentifier,
            applicationName: application.localizedName
        )
        focusValidationTask = Task { [weak self] in
            if delay > .zero { try? await Task.sleep(for: delay) }
            guard !Task.isCancelled, let self else { return }
            let isSafe = await self.securityChecker.allowsExpansion(in: destination)
            let settings = self.settingsStore.settings.clipboard
            guard !Task.isCancelled,
                  self.frontmostApplicationMatches(destination),
                  !settings.isApplicationExcluded(bundleIdentifier),
                  settings.appRule(for: bundleIdentifier)?.allowsTextExpansion != false
            else { return }
            self.keyboardService?.updateDestination(destination, allowsExpansion: isSafe)
        }
    }

    func suspendForPrivacy() {
        isSuspended = true
        disableRuntime(state: .disabled, error: nil)
    }

    func resumeAfterPrivacy(allowingRuntime: Bool = true) {
        guard isSuspended else { return }
        isSuspended = false
        if allowingRuntime { scheduleApply(settingsStore.settings.clipboard) }
    }

    func cancelTasks() {
        reloadGeneration += 1
        reloadTask?.cancel()
        contextTask?.cancel()
        expansionTask?.cancel()
        focusValidationTask?.cancel()
        applyTask?.cancel()
        reloadTask = nil
        contextTask = nil
        expansionTask = nil
        focusValidationTask = nil
        applyTask = nil
    }

    func clearSensitiveState() {
        snippetsByID.removeAll(keepingCapacity: false)
        clipboardTexts.removeAll(keepingCapacity: false)
        enabledSnippetCount = 0
    }

    private func disableRuntime(state nextState: ClipboardTextExpansionRuntimeState, error: String?) {
        cancelTasks()
        keyboardService?.stop()
        keyboardService = nil
        focusMonitor?.stop()
        clearSensitiveState()
        state = nextState
        lastError = error
    }

    private func extractTexts(from items: [ClipboardItem]) async -> [String] {
        var texts: [String] = []
        for item in items {
            if let text = await textExtractor.text(from: item) {
                texts.append(String(text.prefix(200_000)))
            }
        }
        return texts
    }

    private func reportLoadFailure() {
        state = .failed
        lastError = L10n.string(
            "clipboard.expansion.error.load",
            "Die verschlüsselten Snippets konnten nicht geladen werden."
        )
        DisplayPilotLog.clipboard.error("Clipboard text expansion snippet load failed without content disclosure")
    }
}
