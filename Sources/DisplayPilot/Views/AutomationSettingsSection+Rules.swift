import SwiftUI

extension AutomationSettingsSection {
    var ruleList: some View {
        VStack(alignment: .leading, spacing: 8) {
            if automationStore.rules.isEmpty {
                Text(L10n.string("automation.empty", "Noch keine Automation angelegt."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                ForEach(automationStore.rules) { rule in
                    AutomationRuleButton(
                        rule: rule,
                        isSelected: automationStore.selectedRule?.id == rule.id,
                        onSelect: { automationStore.selectRule(rule.id) },
                        hasShortcutConflict: conflictingRuleIDs.contains(rule.id),
                        isEnabled: Binding(
                            get: { rule.isEnabled },
                            set: { value in
                                automationStore.updateRule(id: rule.id) { $0.isEnabled = value }
                            }
                        )
                    )
                }
            }

            Divider()

            HStack(spacing: 6) {
                Button {
                    automationStore.addRule()
                } label: {
                    Image(systemName: "plus")
                }
                .buttonStyle(.glass)
                .help(L10n.string("automation.add", "Regel hinzufügen"))

                Button {
                    automationStore.duplicateSelectedRule()
                } label: {
                    Image(systemName: "plus.square.on.square")
                }
                .buttonStyle(.glass)
                .disabled(automationStore.selectedRule == nil)
                .help(L10n.string("automation.duplicate", "Regel duplizieren"))

                Button {
                    automationStore.removeSelectedRule()
                } label: {
                    Image(systemName: "trash")
                }
                .buttonStyle(.glass)
                .disabled(automationStore.selectedRule == nil)
                .help(L10n.string("automation.remove", "Regel entfernen"))
            }
        }
    }

    @ViewBuilder
    var ruleDetail: some View {
        if let rule = automationStore.selectedRule {
            VStack(alignment: .leading, spacing: 12) {
                ruleIdentityEditor(rule)

                triggerEditor(rule)
                if let conflict = shortcutConflict(for: rule) {
                    StatusMessageView(message: shortcutConflictDetail(conflict), style: .warning)
                }
                debounceEditor(rule)
                conditionsEditor(rule)
                actionsEditor(rule)
            }
        } else {
            VStack(alignment: .leading, spacing: 8) {
                Text(L10n.string("automation.empty", "Noch keine Automation angelegt."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Button {
                    automationStore.addRule()
                } label: {
                    Label(L10n.string("automation.add", "Regel hinzufügen"), systemImage: "plus")
                }
                .buttonStyle(.glass)
            }
        }
    }

    private func ruleIdentityEditor(_ rule: AutomationRule) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 10) {
                ruleNameEditor
                ruleEnabledToggle(rule)
                ruleDryRunToggle(rule)
                testRuleButton
            }
            .frame(minWidth: 520, alignment: .leading)

            VStack(alignment: .leading, spacing: 8) {
                ruleNameEditor
                HStack(spacing: 12) {
                    ruleEnabledToggle(rule)
                    ruleDryRunToggle(rule)
                    Spacer(minLength: 0)
                    testRuleButton
                }
            }
        }
    }

    private var ruleNameEditor: some View {
        TextField(
            L10n.string("automation.name", "Regelname"),
            text: Binding(
                get: { automationStore.selectedRule?.name ?? "" },
                set: { name in automationStore.updateSelectedRule { $0.name = name } }
            )
        )
        .textFieldStyle(.roundedBorder)
        .frame(minWidth: 180)
    }

    private func ruleEnabledToggle(_ rule: AutomationRule) -> some View {
        Toggle(
            L10n.string("automation.enabled", "Aktiv"),
            isOn: Binding(
                get: { rule.isEnabled },
                set: { value in automationStore.updateSelectedRule { $0.isEnabled = value } }
            )
        )
        .toggleStyle(.switch)
        .lineLimit(1)
        .fixedSize(horizontal: true, vertical: false)
    }

    private func ruleDryRunToggle(_ rule: AutomationRule) -> some View {
        Toggle(
            L10n.string("automation.dryRun", "Nur testen"),
            isOn: Binding(
                get: { rule.isDryRun },
                set: { value in automationStore.updateSelectedRule { $0.isDryRun = value } }
            )
        )
        .toggleStyle(.checkbox)
        .lineLimit(1)
        .fixedSize(horizontal: true, vertical: false)
    }

    private var testRuleButton: some View {
        Button {
            testSelectedRule()
        } label: {
            Label(L10n.string("automation.test.run", "Testen"), systemImage: "play")
        }
        .buttonStyle(.glass)
        .lineLimit(1)
        .fixedSize(horizontal: true, vertical: false)
        .disabled(automationStore.isRunning)
        .help(L10n.string(
            "automation.test.help",
            "Führt diese Regel jetzt mit aktuellem Zustand aus. Trigger und Aktiv-Schalter werden ignoriert; Bedingungen müssen erfüllt sein."
        ))
    }
}
