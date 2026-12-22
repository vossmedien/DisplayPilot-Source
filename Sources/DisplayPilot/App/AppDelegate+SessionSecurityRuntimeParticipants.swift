import DisplayHardwareClient
import Foundation
import SessionSecurity

extension AppDelegate {
    func registerInteractionParticipants(
        with coordinator: SessionSecurityCoordinator
    ) {
        let smartPaste = container.smartPasteCoordinator
        coordinator.register(.init(
            identifier: SessionSecurityParticipantID.smartPaste,
            beginSuspension: { [weak smartPaste] in smartPaste?.beginSessionSecuritySuspension() },
            cleanup: { [weak smartPaste] in await smartPaste?.purgeForSessionSecurity() },
            canResume: { [weak smartPaste] in
                smartPaste?.permissionChecker.isAccessibilityTrusted(prompt: false) ?? false
            },
            resume: {},
            activate: { [weak self, weak smartPaste] in
                await smartPaste?.resumeAfterSessionSecurity(
                    allowingRuntime: self?.isCoreFeatureEnabled(.clipboardSmartPaste) == true
                )
            }
        ))

        let switcher = windowSwitcherCoordinator
        coordinator.register(.init(
            identifier: SessionSecurityParticipantID.windowSwitcher,
            beginSuspension: { [weak switcher] in switcher?.suspendForSessionSecurity() },
            purge: { [weak switcher] in switcher?.purgeForSessionSecurity() },
            canResume: { [weak switcher] in
                switcher?.canResumeAfterSessionSecurity() ?? false
            },
            resume: {},
            activate: { [weak switcher] in switcher?.resumeAfterSessionSecurity() }
        ))

        registerExtensionRuntimeParticipant(
            with: coordinator,
            extensions: container.extensionPlatformStore
        )
    }

    func registerExtensionRuntimeParticipant(
        with coordinator: SessionSecurityCoordinator,
        extensions: ExtensionPlatformStore,
        finderCutPasteGate: FinderCutPasteSessionSecurityGate = .shared
    ) {
        coordinator.register(.init(
            identifier: SessionSecurityParticipantID.extensionRuntime,
            beginSuspension: { [weak extensions] in
                finderCutPasteGate.suspend()
                extensions?.beginSessionSecuritySuspension()
            },
            cleanup: { [weak extensions] in await extensions?.purgeForSessionSecurity() },
            resume: { [weak extensions] in
                await extensions?.prepareSessionSecurityResume()
            },
            // The Finder service refuses to start behind a closed gate, so the
            // gate opens before the extensions restart. A lock arriving in the
            // meantime closes it again through beginSuspension.
            activate: { [weak extensions] in
                finderCutPasteGate.resume()
                _ = await extensions?.activateAfterSessionSecurity()
            }
        ))
    }

    func registerRuntimeParticipants(
        with coordinator: SessionSecurityCoordinator
    ) {
        let automation = automationEventRouter
        let automationStore = container.automationStore
        coordinator.register(.init(
            identifier: SessionSecurityParticipantID.automation,
            beginSuspension: { [weak automation, weak automationStore] in
                automation?.beginSessionSecuritySuspension()
                automationStore?.suspendForRuntimeAccess()
            },
            cleanup: { [weak automation] in await automation?.purgeForSessionSecurity() },
            resume: { [weak self, weak automation] in
                await automation?.prepareSessionSecurityResume(
                    allowingRuntime: self?.isCoreFeatureEnabled(.automation) == true
                )
            },
            activate: { [weak automation] in automation?.activateAfterSessionSecurity() }
        ))

        let workspaceAutopilot = container.workspaceAutopilotStore
        let windowLayout = container.windowLayoutStore
        let windowTabGroups = container.windowTabGroupStore
        coordinator.register(.init(
            identifier: SessionSecurityParticipantID.workspaceAutopilot,
            beginSuspension: { [weak workspaceAutopilot, weak windowLayout, weak windowTabGroups] in
                workspaceAutopilot?.beginSessionSecuritySuspension()
                windowLayout?.beginSessionSecuritySuspension()
                windowTabGroups?.beginSessionSecuritySuspension()
            },
            resume: {},
            activate: { [weak workspaceAutopilot, weak windowLayout, weak windowTabGroups] in
                workspaceAutopilot?.resumeAfterSessionSecurity()
                windowLayout?.resumeAfterSessionSecurity()
                windowTabGroups?.resumeAfterSessionSecurity()
            }
        ))

        let input = container.inputSwitchStore
        coordinator.register(.init(
            identifier: SessionSecurityParticipantID.inputAndNetwork,
            beginSuspension: { [weak input] in input?.beginSessionSecuritySuspension() },
            cleanup: { [weak input] in await input?.purgeForSessionSecurity() },
            resume: {},
            activate: { [weak input] in
                await input?.resumeAfterSessionSecurity()
                input?.refreshLGTrustState()
            }
        ))

        registerHardwareParticipant(with: coordinator)
        let adaptive = container.adaptiveDisplayStore
        coordinator.register(.init(
            identifier: SessionSecurityParticipantID.adaptiveDisplay,
            beginSuspension: { [weak adaptive] in adaptive?.suspendForSleep() },
            resume: {},
            activate: { [weak adaptive] in adaptive?.resumeAfterWake() }
        ))
        registerActionSurfaceParticipant(with: coordinator)
        registerAvailabilitySessionParticipants(with: coordinator)
    }

    func registerActionSurfaceParticipant(
        with coordinator: SessionSecurityCoordinator
    ) {
        // Hot keys and event taps check the session gate themselves, and that
        // gate only opens after every participant has activated. They therefore
        // come back in `sessionSecurityDidBecomeReady`, not in `activate`.
        coordinator.register(.init(
            identifier: SessionSecurityParticipantID.actionSurfaces,
            beginSuspension: { [weak self] in self?.suspendSessionActionSurfaces() },
            resume: {}
        ))
    }

    private func registerAvailabilitySessionParticipants(
        with coordinator: SessionSecurityCoordinator
    ) {
        let alwaysAwake = container.alwaysAwakeStore
        coordinator.register(.init(
            identifier: SessionSecurityParticipantID.alwaysAwake,
            beginSuspension: { [weak alwaysAwake] in
                alwaysAwake?.beginSessionSecuritySuspension()
            },
            resume: {},
            activate: { [weak alwaysAwake] in alwaysAwake?.resumeAfterSessionSecurity() }
        ))

        let menuBar = menuBarControlCoordinator
        let menuBarStore = container.menuBarControlStore
        coordinator.register(.init(
            identifier: SessionSecurityParticipantID.menuBarControl,
            beginSuspension: { [weak menuBar, weak menuBarStore] in
                if let menuBar {
                    menuBar.beginSessionSecuritySuspension()
                } else {
                    menuBarStore?.beginSessionSecuritySuspension()
                }
            },
            resume: {},
            activate: { [weak self, weak menuBar, weak menuBarStore] in
                let allowsRuntime = self?.isCoreFeatureEnabled(.menuBarControl) == true
                    && self?.container.settingsStore.settings.menuBarControl.isEnabled == true
                if let menuBar {
                    menuBar.resumeAfterSessionSecurity(allowingRuntime: allowsRuntime)
                } else {
                    menuBarStore?.resumeAfterSessionSecurity()
                    if allowsRuntime { menuBarStore?.start() }
                }
            }
        ))

        let hygiene = container.clipboardAutoClearCoordinator
        coordinator.register(.init(
            identifier: SessionSecurityParticipantID.clipboardHygiene,
            beginSuspension: { [weak hygiene] in hygiene?.beginSessionSecuritySuspension() },
            resume: {},
            activate: { [weak self, weak hygiene] in
                guard let self else { return }
                let selection = CoreFeatureRuntimeSelection(
                    settings: self.container.settingsStore.settings
                )
                hygiene?.resumeAfterSessionSecurity(
                    allowingRuntime: selection.clipboardHygiene
                        && self.isCoreFeatureEnabled(.clipboardHygiene)
                )
            }
        ))
    }

    private func registerHardwareParticipant(
        with coordinator: SessionSecurityCoordinator
    ) {
        let scheduler = DisplayHardwareClientRuntime.sharedScheduler
        let display = container.displayStore
        let hardware = container.hardwareStore
        let scaling = container.scalingStore
        let dimming = container.dimmingStore
        coordinator.register(.init(
            identifier: SessionSecurityParticipantID.displayHardware,
            beginSuspension: { [weak display, weak hardware, weak scaling, weak dimming] in
                scheduler.beginSessionSecuritySuspension()
                display?.beginSessionSecuritySuspension()
                hardware?.beginSessionSecuritySuspension()
                scaling?.beginSessionSecuritySuspension()
                dimming?.beginSessionSecuritySuspension()
            },
            purge: { [weak hardware] in hardware?.purgeForSessionSecurity() },
            cleanup: { await scheduler.suspend() },
            resume: {
                await scheduler.prepareSessionSecurityResume()
            },
            activate: { [weak display, weak hardware, weak scaling, weak dimming] in
                scheduler.completeSessionSecurityResume()
                hardware?.resumeAfterSessionSecurity()
                display?.resumeAfterSessionSecurity()
                scaling?.resumeAfterSessionSecurity()
                dimming?.resumeAfterSessionSecurity()
            }
        ))
    }
}
