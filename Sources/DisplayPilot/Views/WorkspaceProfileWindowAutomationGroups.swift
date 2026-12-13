import SwiftUI

extension WorkspaceProfileSettingsSection {
    func windowsGroup(_ profile: WorkspaceProfile) -> some View {
        WorkspaceBuilderGroupCard(
            group: .windows,
            isEnabled: Binding(
                get: { profile.windowLayoutSnapshotID != nil },
                set: { enabled in
                    if enabled {
                        workspaceProfileStore.updateSelectedProfile {
                            $0.windowLayoutSnapshotID = windowLayoutStore.snapshots.first?.id
                        }
                    } else {
                        workspaceProfileStore.updateSelectedProfile { $0.windowLayoutSnapshotID = nil }
                    }
                }
            ),
            savedValue: windowLayoutTitle(for: profile),
            notice: groupNotice(.windows, profile: profile),
            captureAction: { captureWindowLayoutIntoProfile() }
        ) {
            Picker(
                L10n.string("workspace.windowLayout", "Fensterlayout"),
                selection: Binding<String?>(
                    get: { profile.windowLayoutSnapshotID },
                    set: { newValue in workspaceProfileStore.updateSelectedProfile { $0.windowLayoutSnapshotID = newValue } }
                )
            ) {
                ForEach(windowLayoutStore.snapshots) { snapshot in
                    Text(snapshot.name).tag(Optional(snapshot.id))
                }
            }
            .labelsHidden()
        }
    }

    func alwaysAwakeGroup(_ profile: WorkspaceProfile) -> some View {
        WorkspaceBuilderGroupCard(
            group: .alwaysAwake,
            isEnabled: Binding(
                get: { profile.alwaysAwakeEnabled != nil },
                set: { enabled in
                    workspaceProfileStore.updateSelectedProfile {
                        $0.alwaysAwakeEnabled = enabled ? alwaysAwakeStore.isEnabled : nil
                    }
                }
            ),
            savedValue: alwaysAwakeTitle(for: profile),
            notice: groupNotice(.alwaysAwake, profile: profile),
            captureAction: { workspaceProfileStore.captureCurrentAlwaysAwake(from: alwaysAwakeStore) }
        ) {
            Picker(
                L10n.string("workspace.alwaysAwake", "Wachhalten"),
                selection: Binding<Int>(
                    get: { alwaysAwakeSelectionValue(for: profile.alwaysAwakeEnabled) },
                    set: { newValue in
                        workspaceProfileStore.updateSelectedProfile {
                            $0.alwaysAwakeEnabled = alwaysAwakeValue(for: newValue)
                        }
                    }
                )
            ) {
                Text(L10n.string("workspace.alwaysAwakeEnable", "Aktivieren")).tag(1)
                Text(L10n.string("workspace.alwaysAwakeDisable", "Deaktivieren")).tag(0)
            }
            .labelsHidden()
        }
    }

    func windowSwitcherGroup(_ profile: WorkspaceProfile) -> some View {
        WorkspaceBuilderGroupCard(
            group: .windowSwitcher,
            isEnabled: Binding(
                get: { profile.windowSwitcherScope != nil },
                set: { enabled in
                    enabled
                        ? workspaceProfileStore.captureCurrentWindowSwitcherScope(from: windowSwitcherStore)
                        : workspaceProfileStore.updateSelectedProfile { $0.windowSwitcherScope = nil }
                }
            ),
            savedValue: windowSwitcherScopeTitle(for: profile),
            savedDetail: windowSwitcherScopeDetail(for: profile),
            notice: groupNotice(.windowSwitcher, profile: profile),
            captureAction: { workspaceProfileStore.captureCurrentWindowSwitcherScope(from: windowSwitcherStore) }
        ) {
            VStack(alignment: .leading, spacing: 6) {
                Picker(
                    L10n.string("windowSwitcher.screenScope", "Display-Bereich"),
                    selection: switcherScopeBinding(profile, keyPath: \.screenScope)
                ) {
                    ForEach(WindowSwitcherScreenScope.allCases) { scope in
                        Text(scope.title).tag(scope)
                    }
                }

                Picker(
                    L10n.string("windowSwitcher.spaceScope", "Space-Bereich"),
                    selection: switcherScopeBinding(profile, keyPath: \.spaceScope)
                ) {
                    ForEach(WindowSwitcherSpaceScope.allCases) { scope in
                        Text(scope.title).tag(scope)
                    }
                }

                Picker(
                    L10n.string("windowSwitcher.shortcut.primary", "Fenster wechseln"),
                    selection: switcherScopeBinding(profile, keyPath: \.primaryShortcutScope)
                ) {
                    ForEach(WindowSwitcherShortcutScope.allCases) { scope in
                        Text(scope.title).tag(scope)
                    }
                }
            }
        }
    }

    func automationGroup(_ profile: WorkspaceProfile) -> some View {
        let summary = automationSummary(for: profile)

        return WorkspaceBuilderGroupCard(
            group: .automation,
            isEnabled: Binding(
                get: { !profile.automationRuleIDs.isEmpty },
                set: { enabled in
                    enabled
                        ? addAutomationTemplates(for: profile)
                        : workspaceProfileStore.updateSelectedProfile { $0.automationRuleIDs = [] }
                }
            ),
            savedValue: summary.title,
            savedDetail: summary.detail,
            notice: groupNotice(.automation, profile: profile),
            captureAction: { addAutomationTemplates(for: profile) }
        )
    }

    private func switcherScopeBinding<Value>(
        _ profile: WorkspaceProfile,
        keyPath: WritableKeyPath<WorkspaceWindowSwitcherScope, Value>
    ) -> Binding<Value> {
        Binding(
            get: { (profile.windowSwitcherScope ?? WorkspaceWindowSwitcherScope(settings: windowSwitcherStore.settings))[keyPath: keyPath] },
            set: { newValue in
                workspaceProfileStore.updateSelectedProfile {
                    var scope = $0.windowSwitcherScope ?? WorkspaceWindowSwitcherScope(settings: windowSwitcherStore.settings)
                    scope[keyPath: keyPath] = newValue
                    $0.windowSwitcherScope = scope
                }
            }
        )
    }
}
