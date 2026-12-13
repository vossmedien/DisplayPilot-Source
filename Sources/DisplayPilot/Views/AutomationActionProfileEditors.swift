import SwiftUI

struct AutomationWorkspaceActionPicker: View {
    let profileID: String
    let profiles: [WorkspaceProfile]
    let onChange: (String) -> Void

    var body: some View {
        Picker(
            L10n.string("automation.action.applyWorkspace", "Workspace anwenden"),
            selection: Binding(get: { profileID }, set: { onChange($0) })
        ) {
            ForEach(profiles) { profile in
                Text(profile.name).tag(profile.id)
            }
            if !profileID.isEmpty, !profiles.contains(where: { $0.id == profileID }) {
                Text(L10n.format(
                    "automation.workspace.savedProfile",
                    "Gespeicherter Workspace: %@",
                    profileID
                ))
                .tag(profileID)
            }
            if profiles.isEmpty, profileID.isEmpty {
                Text(L10n.string("automation.workspace.empty", "Noch kein Workspace verfügbar."))
                    .tag("")
            }
        }
        .labelsHidden()
        .pickerStyle(.menu)
    }
}

struct AutomationDisplayPresetActionPicker: View {
    let presetID: String
    let presets: [DisplayPreset]
    let onChange: (String) -> Void

    var body: some View {
        Picker(
            L10n.string("automation.action.applyDisplayPreset", "Display-Layout anwenden"),
            selection: Binding(get: { presetID }, set: { onChange($0) })
        ) {
            ForEach(presets) { preset in
                Label(preset.title, systemImage: preset.symbolName).tag(preset.id)
            }
            if !presetID.isEmpty, !presets.contains(where: { $0.id == presetID }) {
                Text(L10n.format("automation.displayPreset.saved", "Gespeichertes Layout: %@", presetID)).tag(presetID)
            }
            if presets.isEmpty, presetID.isEmpty {
                Text(L10n.string("automation.displayPreset.empty", "Noch kein Display-Layout verfügbar."))
                    .tag("")
            }
        }
        .labelsHidden()
        .pickerStyle(.menu)
    }
}

struct AutomationInputActionPicker: View {
    let profileID: String
    let profiles: [InputRoutingProfile]
    let inputTitle: (InputRoutingProfile) -> String
    let onChange: (String) -> Void

    var body: some View {
        Picker(
            L10n.string("automation.action.switchInput", "Input wechseln"),
            selection: Binding(get: { profileID }, set: { onChange($0) })
        ) {
            ForEach(profiles) { profile in
                Text(inputTitle(profile)).tag(profile.id)
            }
            if !profileID.isEmpty, !profiles.contains(where: { $0.id == profileID }) {
                Text(L10n.format(
                    "automation.input.savedProfile",
                    "Gespeichertes Input-Profil: %@",
                    profileID
                ))
                .tag(profileID)
            }
            if profiles.isEmpty, profileID.isEmpty {
                Text(L10n.string("automation.input.empty", "Noch kein Input-Profil verfügbar."))
                    .tag("")
            }
        }
        .labelsHidden()
        .pickerStyle(.menu)
    }
}

struct AutomationWindowLayoutActionPicker: View {
    let snapshotID: String
    let layouts: [WindowLayoutSnapshot]
    let onChange: (String) -> Void

    var body: some View {
        Picker(
            L10n.string("automation.action.restoreWindows", "Fensterlayout wiederherstellen"),
            selection: Binding(get: { snapshotID }, set: { onChange($0) })
        ) {
            ForEach(layouts) { snapshot in
                Text(snapshot.name).tag(snapshot.id)
            }
            if !snapshotID.isEmpty, !layouts.contains(where: { $0.id == snapshotID }) {
                Text(L10n.format(
                    "automation.windowLayout.saved",
                    "Gespeichertes Fensterlayout: %@",
                    snapshotID
                ))
                .tag(snapshotID)
            }
            if layouts.isEmpty, snapshotID.isEmpty {
                Text(L10n.string("windows.layout.empty", "Noch kein Fensterlayout gespeichert.")).tag("")
            }
        }
        .labelsHidden()
        .pickerStyle(.menu)
    }
}

struct AutomationWindowSnapPresetActionPicker: View {
    let presetID: String
    let presets: [WindowSnapPreset]
    let onChange: (String) -> Void

    var body: some View {
        Picker(
            L10n.string("automation.action.applyWindowSnapPreset", "Fensterposition anwenden"),
            selection: Binding(get: { presetID }, set: { onChange($0) })
        ) {
            ForEach(presets) { preset in
                Text(preset.displayName).tag(preset.id)
            }
            if hasSavedPresetFallback {
                Text(L10n.format("automation.windowSnapPreset.saved", "Gespeicherte Position: %@", presetID)).tag(presetID)
            }
            if presets.isEmpty {
                Text(L10n.string("windows.customSnap.empty", "Noch keine Position gespeichert.")).tag("")
            }
        }
        .labelsHidden()
        .pickerStyle(.menu)
    }

    private var hasSavedPresetFallback: Bool {
        !presetID.isEmpty && !presets.contains { $0.id == presetID }
    }
}
