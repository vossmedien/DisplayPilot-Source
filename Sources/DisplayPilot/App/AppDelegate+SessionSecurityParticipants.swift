import DisplayHardwareClient
import Foundation
import SessionSecurity

extension AppDelegate {
    func registerSessionSecurityParticipants(
        with coordinator: SessionSecurityCoordinator
    ) {
        let commercial = container.commercialStateStore
        coordinator.register(.init(
            identifier: SessionSecurityParticipantID.commercialNetwork,
            beginSuspension: { [weak commercial] in
                commercial?.beginSessionSecurityNetworkSuspension()
            },
            resume: {}
        ))
        registerClipboardParticipants(with: coordinator)
        registerInteractionParticipants(with: coordinator)
        registerRuntimeParticipants(with: coordinator)
    }

    private func registerClipboardParticipants(
        with coordinator: SessionSecurityCoordinator
    ) {
        let repository = container.clipboardRepositoryProvider
        coordinator.register(.init(
            identifier: SessionSecurityParticipantID.clipboardRepository,
            beginSuspension: { [weak repository] in repository?.beginSessionSecuritySuspension() },
            cleanup: { [weak repository] in await repository?.purgeForSessionSecurity() },
            resume: {},
            activate: { [weak repository] in await repository?.resumeAfterSessionSecurity() }
        ))
        registerClipboardStore(
            coordinator,
            identifier: SessionSecurityParticipantID.clipboardCapture,
            begin: { [weak store = container.clipboardCaptureStore] in
                store?.beginSessionSecuritySuspension()
            },
            purge: { [weak store = container.clipboardCaptureStore] in
                await store?.purgeForSessionSecurity()
            },
            canResume: { [weak privacy = container.privacyGuardStore] in
                guard let presentation = privacy?.settings.presentation else { return false }
                return !presentation.isActive() || !presentation.pausesClipboardCapture
            },
            resume: {},
            activate: { [weak self, weak store = container.clipboardCaptureStore] in
                await store?.resumeAfterSessionSecurity(
                    allowingRuntime: self?.isCoreFeatureEnabled(.clipboardHistory) == true
                )
            }
        )
        registerClipboardStore(
            coordinator,
            identifier: SessionSecurityParticipantID.clipboardSync,
            begin: { [weak store = container.clipboardSyncStore] in
                store?.beginSessionSecuritySuspension()
            },
            purge: { [weak store = container.clipboardSyncStore] in
                await store?.purgeForSessionSecurity()
            },
            resume: {},
            activate: { [weak self, weak store = container.clipboardSyncStore] in
                await store?.resumeAfterSessionSecurity(
                    allowingRuntime: self?.isCoreFeatureEnabled(.clipboardSync) == true
                )
            }
        )
        registerClipboardPresentationParticipants(with: coordinator)
        let sequentialPaste = container.clipboardSequentialPasteCoordinator
        coordinator.register(.init(
            identifier: "clipboard-sequential-paste",
            beginSuspension: { [weak sequentialPaste] in
                sequentialPaste?.beginSessionSecuritySuspension()
            },
            cleanup: { [weak sequentialPaste] in
                await sequentialPaste?.purgeForSessionSecurity()
            },
            resume: {},
            activate: { [weak self, weak sequentialPaste] in
                await sequentialPaste?.resumeAfterSessionSecurity(
                    allowingRuntime: self?.isCoreFeatureEnabled(.clipboardSequentialPaste) == true
                )
            }
        ))
    }

    private func registerClipboardPresentationParticipants(
        with coordinator: SessionSecurityCoordinator
    ) {
        registerClipboardStore(
            coordinator,
            identifier: SessionSecurityParticipantID.clipboardShelf,
            begin: { [weak store = container.clipboardShelfStore] in
                store?.beginSessionSecuritySuspension()
            },
            purge: { [weak store = container.clipboardShelfStore] in
                await store?.purgeForSessionSecurity()
            },
            resume: { [weak self, weak store = container.clipboardShelfStore] in
                await store?.prepareSessionSecurityResume(
                    allowingRuntime: self?.isCoreFeatureEnabled(.clipboardShelf) == true
                )
            },
            activate: { [weak store = container.clipboardShelfStore] in
                store?.activateAfterSessionSecurity()
            }
        )
        registerClipboardStore(
            coordinator,
            identifier: SessionSecurityParticipantID.clipboardLibrary,
            begin: { [weak store = container.clipboardLibraryStore] in
                store?.beginSessionSecuritySuspension()
            },
            purge: { [weak store = container.clipboardLibraryStore] in
                await store?.purgeForSessionSecurity()
            },
            canResume: { [weak privacy = container.privacyGuardStore] in
                guard let presentation = privacy?.settings.presentation else { return false }
                return !presentation.isActive() || !presentation.hidesClipboardContent
            },
            resume: {},
            activate: { [weak self, weak store = container.clipboardLibraryStore] in
                await store?.resumeAfterSessionSecurity(
                    allowingRuntime: self?.isCoreFeatureEnabled(.clipboardHistory) == true
                )
            }
        )
        let expansion = container.clipboardTextExpansionCoordinator
        let privacy = container.privacyGuardStore
        coordinator.register(.init(
            identifier: SessionSecurityParticipantID.clipboardExpansion,
            beginSuspension: { [weak expansion] in expansion?.suspendForPrivacy() },
            purge: { [weak expansion] in expansion?.clearSensitiveState() },
            canResume: { [weak expansion, weak privacy] in
                guard let expansion, let privacy else { return false }
                let settings = expansion.settingsStore.settings.clipboard
                let presentation = privacy.settings.presentation
                guard !presentation.isActive() || !presentation.suppressesCaptureOverlays else {
                    return false
                }
                guard settings.isTextExpansionEnabled else { return true }
                return expansion.permissionChecker.isAccessibilityTrusted(prompt: false) &&
                    expansion.permissionChecker.isInputMonitoringTrusted(prompt: false)
            },
            resume: {},
            activate: { [weak self, weak expansion] in
                expansion?.resumeAfterPrivacy(
                    allowingRuntime: self?.isCoreFeatureEnabled(.clipboardTextExpansion) == true
                )
            }
        ))
    }

    private func registerClipboardStore(
        _ coordinator: SessionSecurityCoordinator,
        identifier: String,
        begin: @escaping @MainActor () -> Void,
        purge: @escaping @MainActor () async -> Void,
        canResume: @escaping @MainActor () async -> Bool = { true },
        resume: @escaping @MainActor () async -> Void,
        activate: @escaping @MainActor () async -> Void = {}
    ) {
        coordinator.register(.init(
            identifier: identifier,
            beginSuspension: begin,
            cleanup: purge,
            canResume: canResume,
            resume: resume,
            activate: activate
        ))
    }
}
