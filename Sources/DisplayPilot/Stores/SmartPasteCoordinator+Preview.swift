import Foundation

@MainActor
extension SmartPasteCoordinator {
    func refreshPreview() async {
        guard let context = targetContext else { return }
        let format = selectedFormat
        isProcessing = true
        error = nil
        let containsSecret = secretDetector.containsLikelySecret(in: sourceText)
        do {
            guard isFormatAvailable(format) else { throw SmartPasteError.cleanURLUnavailable }
            let output: String
            if format.usesLocalModel {
                let clipboardSettings = settingsStore.settings.clipboard
                let rule = clipboardSettings.appRule(for: context.bundleIdentifier)
                guard clipboardSettings.smartPaste.allowsLocalModel,
                      rule?.allowsSmartPasteLocalModel == true else { throw SmartPasteError.localModelDisabled }
                guard !containsSecret else { throw SmartPasteError.secretCannotUseModel }
                guard FoundationModelSmartPasteTransformer.isModelAvailable else {
                    throw SmartPasteError.localModelUnavailable
                }
                output = try await modelTransformer.transform(
                    sourceText,
                    format: format,
                    timeout: clipboardSettings.smartPaste.modelTimeoutSeconds
                )
            } else {
                let transformed = try await transformationService.transform(
                    sourceItems,
                    using: try deterministicOperation(for: format)
                )
                guard let transformedText = await textExtractor.text(from: transformed) else {
                    throw SmartPasteError.noText
                }
                output = transformedText
            }
            guard !Task.isCancelled else { return }
            guard isFormatAvailable(format) else { throw SmartPasteError.cleanURLUnavailable }
            let terminalRisk = context.kind == .terminal && output.contains(where: \.isNewline)
            preview = SmartPastePreview(
                sourceText: sourceText,
                outputText: output,
                sourceFormat: sourceFormat,
                targetFormat: format.localizedTitle,
                targetApplication: context.applicationName,
                targetKind: context.kind,
                containsLikelySecret: containsSecret,
                requiresTerminalConfirmation: terminalRisk
            )
            isProcessing = false
            applySafeQuickModeIfAllowed()
        } catch {
            guard !Task.isCancelled else { return }
            self.error = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            self.isProcessing = false
        }
    }

    func applySafeQuickModeIfAllowed() {
        guard let preview, let context = targetContext else { return }
        let clipboardSettings = settingsStore.settings.clipboard
        let rule = clipboardSettings.appRule(for: context.bundleIdentifier)
        guard clipboardSettings.smartPaste.usesSafeQuickMode,
              rule?.smartPasteAlwaysShowsPreview == false,
              !selectedFormat.usesLocalModel,
              !preview.containsLikelySecret,
              !preview.requiresTerminalConfirmation else { return }
        commit()
    }

    func restorePendingPasteboardIfNeeded() {
        guard let pendingRestore else { return }
        finishTemporaryPasteboardWrite(pendingRestore)
    }

    func beginTemporaryPasteboardWrite(
        _ text: String,
        asTabularText: Bool,
        restoring snapshot: SmartPastePasteboardSnapshot
    ) throws -> SmartPastePasteboardRestoreLease {
        let lease = try pasteboard.beginTemporaryWrite(
            text,
            asTabularText: asTabularText,
            restoring: snapshot
        )
        pendingRestore = lease
        return lease
    }

    func finishTemporaryPasteboardWrite(
        _ lease: SmartPastePasteboardRestoreLease
    ) {
        guard pendingRestore?.id == lease.id else { return }
        pendingRestore = nil
        guard !pasteboard.restore(lease) else { return }
        guard !isSessionSecuritySuspended else { return }
        lastMessage = L10n.string(
            "smartPaste.restoreSkipped",
            "Das Pasteboard wurde zwischenzeitlich geändert und deshalb nicht überschrieben."
        )
    }

    func clearPreparedState() {
        isProcessing = false
        preview = nil
        sourceItems = []
        sourceText = ""
        targetContext = nil
        self.snapshot = nil
        hasAcknowledgedTerminalRisk = false
    }

    @discardableResult
    func fail(_ failure: SmartPasteError) -> Bool {
        error = failure.localizedDescription
        lastMessage = nil
        isProcessing = false
        isPresented = false
        return false
    }
}
