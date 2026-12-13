import Foundation

@MainActor
extension ClipboardShelfStore {
    var isAuthenticatingProtectedVault: Bool { protectedVaultAuthenticationToken != nil }

    func unlockProtectedVault() {
        guard scope == .protected,
              !isProtectedVaultUnlocked,
              let token = beginTrackedAction()
        else { return }
        cancelProtectedVaultRefresh()
        protectedVaultError = nil
        let previousLock = protectedVaultLockTask
        beginProtectedVaultAuthentication(token)
        let task = Task { [weak self] in
            guard let self else { return }
            defer {
                _ = self.finishProtectedVaultAuthentication(token, restoringPresentation: false)
                self.finishTrackedAction(token)
            }
            do {
                // Closing revokes the old system context asynchronously. A new
                // explicit open must wait, rather than reuse it in that gap.
                await previousLock?.value
                guard self.isTrackedActionCurrent(token) else { return }
                let records = try await self.sensitiveVault.records(reason: L10n.string(
                    "clipboard.vault.auth.open",
                    "Geschützten Zwischenablage-Tresor öffnen"
                ))
                guard self.isTrackedActionCurrent(token), self.scope == .protected else { return }
                // A changed filter is valid during authentication. The action's
                // presentation token, rather than a repository load, owns this result.
                guard self.finishProtectedVaultAuthentication(token, restoringPresentation: true) else {
                    self.hide()
                    return
                }
                self.protectedRecords = records
                self.hasProtectedVaultRecords = !records.isEmpty
                self.isProtectedVaultUnlocked = true
                self.applyProtectedRecords(query: self.searchText)
                NotificationCenter.default.post(name: .displayPilotClipboardLibraryDidChange, object: nil)
            } catch {
                guard self.isTrackedActionCurrent(token) else { return }
                _ = self.finishProtectedVaultAuthentication(token, restoringPresentation: false)
                self.protectedVaultError = PrivacyRedactor.redactSensitiveText(error.localizedDescription)
                self.lockProtectedVault()
            }
        }
        bindActionTask(task, to: token)
    }

    func beginProtectedVaultAuthentication(_ token: ClipboardShelfActionToken) {
        protectedVaultAuthenticationToken = token
        onProtectedVaultAuthenticationWillBegin?()
    }

    /// `origin` is the scope that started the action: a move out of ordinary
    /// history returns there, the protected scope only while it is unlocked.
    func canReturnFocusAfterProtectedAuthentication(
        presentation: Int,
        origin: ClipboardShelfScope = .protected
    ) -> Bool {
        isPresented && presentationGeneration == presentation
            && scope == origin && (origin != .protected || isProtectedVaultUnlocked)
            && !isAuthenticatingProtectedVault && !isSessionSecuritySuspended
            && runtimeAccessProvider(.clipboardShelf)
    }

    @discardableResult
    func finishProtectedVaultAuthentication(
        _ token: ClipboardShelfActionToken,
        restoringPresentation: Bool
    ) -> Bool {
        guard protectedVaultAuthenticationToken == token else { return false }
        protectedVaultAuthenticationToken = nil
        let permitted = onProtectedVaultAuthenticationDidEnd?(restoringPresentation)
            ?? restoringPresentation
        return restoringPresentation && permitted
    }
}
