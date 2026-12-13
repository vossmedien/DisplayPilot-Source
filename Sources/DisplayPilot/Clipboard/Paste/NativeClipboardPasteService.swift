import AppKit
import Foundation

@MainActor
final class NativeClipboardPasteService: ClipboardPasting {
    private let writeCoordinator: ClipboardWriteCoordinator
    private let permissionChecker: any PermissionChecking
    private let destinationRestorer: any ClipboardDestinationRestoring
    private let shortcutPoster: any ClipboardPasteShortcutPosting
    private let onGeneratedContentRecorded: @MainActor @Sendable () -> Void

    init(
        writer: any ClipboardPasteboardWriting = NativeClipboardPasteboardWriter(),
        generatedContentRecorder: (any ClipboardUserGeneratedContentRecording)? = nil,
        permissionChecker: any PermissionChecking = SystemPermissionChecker(),
        destinationRestorer: any ClipboardDestinationRestoring = NativeClipboardDestinationRestorer(),
        shortcutPoster: any ClipboardPasteShortcutPosting = NativePasteShortcutPoster(),
        onGeneratedContentRecorded: @escaping @MainActor @Sendable () -> Void = {
            NotificationCenter.default.post(name: .displayPilotClipboardLibraryDidChange, object: nil)
        }
    ) {
        self.writeCoordinator = ClipboardWriteCoordinator(
            generatedContentRecorder: generatedContentRecorder,
            pasteboardWriter: writer,
            generatedContentCommitHandler: { outcome in
                switch outcome {
                case .stored, .protected:
                    await onGeneratedContentRecorded()
                case .rejected, .failed:
                    break
                }
            }
        )
        self.permissionChecker = permissionChecker
        self.destinationRestorer = destinationRestorer
        self.shortcutPoster = shortcutPoster
        self.onGeneratedContentRecorded = onGeneratedContentRecorded
    }

    convenience init(
        settingsStore: DisplayPilotSettingsStore,
        repositoryProvider: ClipboardRepositoryProvider,
        writer: any ClipboardPasteboardWriting = NativeClipboardPasteboardWriter(),
        sensitiveVault: any SensitiveClipboardVaultStoring = SensitiveClipboardVaultService.shared,
        featureRuntimeAccessProvider: @escaping ClipboardFeatureRuntimeAccessProvider = { _ in true },
        permissionChecker: any PermissionChecking = SystemPermissionChecker(),
        destinationRestorer: any ClipboardDestinationRestoring = NativeClipboardDestinationRestorer(),
        shortcutPoster: any ClipboardPasteShortcutPosting = NativePasteShortcutPoster(),
        onGeneratedContentRecorded: @escaping @MainActor @Sendable () -> Void = {
            NotificationCenter.default.post(name: .displayPilotClipboardLibraryDidChange, object: nil)
        }
    ) {
        self.init(
            writer: writer,
            generatedContentRecorder: ClipboardUserGeneratedContentRecorder(
                settingsStore: settingsStore,
                repositoryProvider: repositoryProvider,
                sensitiveVault: sensitiveVault,
                featureRuntimeAccessProvider: featureRuntimeAccessProvider
            ),
            permissionChecker: permissionChecker,
            destinationRestorer: destinationRestorer,
            shortcutPoster: shortcutPoster,
            onGeneratedContentRecorded: onGeneratedContentRecorded
        )
    }

    func copyOnly(_ item: ClipboardItem, asPlainText: Bool) async throws {
        try Task.checkCancellation()
        _ = try await writeCoordinator.perform(.replayExistingItem(
            ClipboardPasteboardWriteRequest(item: item, asPlainText: asPlainText)
        ))
    }

    func copyGenerated(_ item: ClipboardItem, asPlainText: Bool) async throws {
        try Task.checkCancellation()
        let result = try await writeCoordinator.perform(.newUserGeneratedContent(
            ClipboardPasteboardWriteRequest(item: item, asPlainText: asPlainText),
            persistence: .recordIfEnabled
        ))
        showVaultNoticeIfCommitted(result)
        try Task.checkCancellation()
    }

    func paste(
        _ item: ClipboardItem,
        to destination: PasteDestinationContext,
        asPlainText: Bool,
        dismissOverlay: @escaping @MainActor @Sendable () async -> Void
    ) async throws {
        try Task.checkCancellation()
        _ = try await writeCoordinator.perform(.replayExistingItem(
            ClipboardPasteboardWriteRequest(item: item, asPlainText: asPlainText)
        ))
        try Task.checkCancellation()
        try await completePaste(to: destination, dismissOverlay: dismissOverlay)
    }

    func pasteGenerated(
        _ item: ClipboardItem,
        to destination: PasteDestinationContext,
        asPlainText: Bool,
        dismissOverlay: @escaping @MainActor @Sendable () async -> Void
    ) async throws {
        try Task.checkCancellation()
        let result = try await writeCoordinator.perform(.newUserGeneratedContent(
            ClipboardPasteboardWriteRequest(item: item, asPlainText: asPlainText),
            persistence: .recordIfEnabled
        ))
        showVaultNoticeIfCommitted(result)
        try Task.checkCancellation()
        try await completePaste(to: destination, dismissOverlay: dismissOverlay)
    }

    private func showVaultNoticeIfCommitted(_ result: ClipboardWriteCoordinatorOutcome) {
        guard case .newUserGeneratedContent(.some(.protected(_))) = result else { return }
        ClipboardCutConfirmationFeedbackService.shared.confirm(.vaultStored(
            processIdentifier: NSWorkspace.shared.frontmostApplication?.processIdentifier ?? 0
        ))
    }

    private func completePaste(
        to destination: PasteDestinationContext,
        dismissOverlay: @escaping @MainActor @Sendable () async -> Void
    ) async throws {
        try Task.checkCancellation()
        guard permissionChecker.isAccessibilityTrusted(prompt: false) else {
            throw ClipboardPasteError.copiedButAccessibilityIsMissing
        }
        try Task.checkCancellation()
        await dismissOverlay()
        try Task.checkCancellation()
        DisplayPilotLog.clipboard.debug("Clipboard direct paste overlay dismissed")
        try await destinationRestorer.restore(destination)
        try Task.checkCancellation()
        try await shortcutPoster.postPasteShortcut(to: destination.processIdentifier)
        DisplayPilotLog.clipboard.debug("Clipboard direct paste shortcut posted")
    }
}
