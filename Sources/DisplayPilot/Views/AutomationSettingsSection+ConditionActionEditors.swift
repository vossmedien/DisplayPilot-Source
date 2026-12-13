import SwiftUI

extension AutomationSettingsSection {
    func conditionsEditor(_ rule: AutomationRule) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(L10n.string("automation.conditions", "Bedingungen"))
                    .font(.caption.weight(.semibold))
                Spacer()
                Menu {
                    ForEach(AutomationConditionKind.userVisibleCases) { kind in
                        Button(kind.title) {
                            automationStore.addCondition(kind)
                        }
                    }
                } label: {
                    Label(L10n.string("automation.condition.add", "Bedingung"), systemImage: "plus")
                }
                .menuStyle(.button)
                .buttonStyle(.glass)
            }

            if rule.conditions.isEmpty {
                Text(L10n.string("automation.conditions.empty", "Keine Bedingungen. Die Regel reagiert auf jeden passenden Trigger."))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            } else {
                VStack(spacing: 7) {
                    ForEach(Array(rule.conditions.enumerated()), id: \.offset) { index, condition in
                        AutomationConditionRow(
                            condition: condition,
                            displayTargets: conditionDisplayTargets,
                            workspaceProfiles: workspaceProfileStore.profiles,
                            inputProfiles: inputSwitchStore.routingProfiles,
                            inputTitle: inputSwitchStore.profileTitle(for:),
                            onChange: { automationStore.updateCondition(at: index, to: $0) },
                            onRemove: { automationStore.removeCondition(at: index) }
                        )
                    }
                }
            }
        }
    }

    func actionsEditor(_ rule: AutomationRule) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(L10n.string("automation.actions", "Aktionen"))
                    .font(.caption.weight(.semibold))
                Spacer()
                Menu {
                    ForEach(AutomationActionKind.allCases.filter { automationStore.isAdvancedModeEnabled || !$0.requiresAdvancedMode }) { kind in
                        Button(kind.title) {
                            automationStore.addAction(kind)
                        }
                    }
                } label: {
                    Label(L10n.string("automation.action.add", "Aktion"), systemImage: "plus")
                }
                .menuStyle(.button)
                .buttonStyle(.glass)
            }

            if rule.actions.isEmpty {
                Text(L10n.string("automation.actions.empty", "Keine Aktionen. Die Regel wird nicht ausgeführt."))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            } else {
                VStack(spacing: 7) {
                    ForEach(Array(rule.actions.enumerated()), id: \.offset) { index, action in
                        AutomationActionRow(
                            action: action,
                            allowsShellActions: automationStore.isAdvancedModeEnabled,
                            displayTargets: actionDisplayTargets,
                            workspaceProfiles: workspaceProfileStore.profiles,
                            inputProfiles: inputSwitchStore.routingProfiles,
                            inputTitle: inputSwitchStore.profileTitle(for:),
                            windowLayouts: windowLayoutStore.snapshots,
                            customSnapPresets: windowLayoutStore.customSnapPresets,
                            scaleOptions: scaleOptions,
                            displayPresets: displayPresetOptions,
                            onChange: { automationStore.updateAction(at: index, to: $0) },
                            onRemove: { automationStore.removeAction(at: index) }
                        )
                    }
                }
            }
        }
    }
}
