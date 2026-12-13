import Foundation

@MainActor
extension SmartPasteCoordinator {
    func commit() {
        guard !isSessionSecuritySuspended,
              !isProcessing,
              let preview,
              let context = targetContext,
              let snapshot else { return }
        let committingFormat = selectedFormat
        guard isFormatAvailable(committingFormat) else {
            error = SmartPasteError.cleanURLUnavailable.localizedDescription
            return
        }
        if preview.requiresTerminalConfirmation && !hasAcknowledgedTerminalRisk {
            error = L10n.string(
                "smartPaste.error.terminalConfirmation",
                "Mehrzeiliger Terminal-Inhalt muss vor dem Einfügen ausdrücklich bestätigt werden."
            )
            return
        }

        isProcessing = true
        error = nil
        preparationTask = Task { @MainActor [weak self] in
            guard let self else { return }
            var restoreLease: SmartPastePasteboardRestoreLease?
            defer {
                if let restoreLease { finishTemporaryPasteboardWrite(restoreLease) }
            }
            do {
                isPresented = false
                try await destinationRestorer.restore(context.destination)
                try Task.checkCancellation()
                guard !isSessionSecuritySuspended else { throw CancellationError() }
                guard isFormatAvailable(committingFormat) else {
                    throw SmartPasteError.cleanURLUnavailable
                }
                let verified = try targetInspector.inspect(context.destination, requiresFrontmost: true)
                guard verified.bundleIdentifier == context.bundleIdentifier else {
                    throw SmartPasteError.destinationChanged
                }
                try Task.checkCancellation()
                let lease = try beginTemporaryPasteboardWrite(
                    preview.outputText,
                    asTabularText: shouldWriteTabularText(for: context),
                    restoring: snapshot
                )
                restoreLease = lease
                try Task.checkCancellation()
                guard !isSessionSecuritySuspended else { throw CancellationError() }
                guard isFormatAvailable(committingFormat) else {
                    throw SmartPasteError.cleanURLUnavailable
                }
                try await shortcutPoster.postPasteShortcut(to: context.destination.processIdentifier)
                lastMessage = L10n.string(
                    "smartPaste.pasted",
                    "Eingefügt. Das vorherige Pasteboard wird automatisch wiederhergestellt; ⌘Z macht das Einfügen in der Ziel-App rückgängig."
                )
                clearPreparedState()
                try? await Task.sleep(for: .milliseconds(900))
            } catch {
                guard !Task.isCancelled, !isSessionSecuritySuspended else { return }
                self.error = (error as? LocalizedError)?.errorDescription
                    ?? SmartPasteError.pasteFailed.localizedDescription
                lastMessage = nil
                isProcessing = false
                isPresented = true
            }
        }
    }
}
