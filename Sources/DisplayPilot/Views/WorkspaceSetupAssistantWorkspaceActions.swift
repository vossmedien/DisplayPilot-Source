import SwiftUI

extension WorkspaceSetupAssistantSection {
    func captureWorkspacePayload(profile: WorkspaceProfile) {
        if capturesLayout {
            workspaceProfileStore.captureCurrentLayout(from: displayStore)
        }
        if capturesBrightness {
            workspaceProfileStore.captureCurrentBrightness(from: dimmingStore)
        }
        if capturesScaling {
            workspaceProfileStore.captureCurrentScaling(from: scalingStore, displays: dimmingStore.displays)
        }
        if capturesPower {
            workspaceProfileStore.captureCurrentPower(from: inputSwitchStore, displays: dimmingStore.displays)
        }
        if capturesWindows, let snapshot = windowLayoutStore.captureNewLayout() {
            workspaceProfileStore.updateSelectedProfile { $0.windowLayoutSnapshotID = snapshot.id }
        }
        if addsAutomationTemplates {
            linkAutomationTemplates(to: profile)
        }
    }

    func linkAutomationTemplates(to profile: WorkspaceProfile) {
        let updatedProfile = workspaceProfileStore.profile(withID: profile.id) ?? profile
        automationStore.addWorkspaceAutomationTemplates(for: updatedProfile)
        workspaceProfileStore.updateSelectedProfile {
            $0.automationRuleIDs = automationStore.rules
                .filter { rule in
                    rule.actions.contains(where: { action in
                        action == .applyWorkspaceProfile(profileID: updatedProfile.id)
                    })
                }
                .map(\.id)
        }
    }

    func applyWorkspaceIfRequested(profile: WorkspaceProfile) {
        guard appliesAfterCreation,
              let updatedProfile = workspaceProfileStore.profile(withID: profile.id)
        else {
            return
        }

        _ = workspaceAutopilotStore.start(updatedProfile)
    }
}
