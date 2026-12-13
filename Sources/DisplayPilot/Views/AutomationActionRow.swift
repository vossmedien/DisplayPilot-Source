import SwiftUI

struct AutomationActionRow: View {
    let action: AutomationAction
    let allowsShellActions: Bool
    let displayTargets: [AutomationDisplayTarget]
    let workspaceProfiles: [WorkspaceProfile]
    let inputProfiles: [InputRoutingProfile]
    let inputTitle: (InputRoutingProfile) -> String
    let windowLayouts: [WindowLayoutSnapshot]
    let customSnapPresets: [WindowSnapPreset]
    let scaleOptions: [String: [DisplayScaleOption]]
    let displayPresets: [DisplayPreset]
    let onChange: (AutomationAction) -> Void
    let onRemove: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) {
                    actionKindPicker
                    actionValue
                        .frame(maxWidth: .infinity, alignment: .leading)
                    removeButton
                }
                .frame(minWidth: 540, maxWidth: .infinity, alignment: .leading)

                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 8) {
                        actionKindPicker
                        Spacer(minLength: 0)
                        removeButton
                    }
                    actionValue
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            if action.kind.requiresAdvancedMode, !allowsShellActions {
                Text(L10n.string("automation.shell.disabled", "Shell-Aktionen sind im erweiterten Modus verfügbar."))
                    .font(.caption2)
                    .foregroundStyle(.orange)
            }
        }
        .padding(7)
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
    }

    private var actionKindPicker: some View {
        AutomationActionKindPicker(
            action: action,
            allowsShellActions: allowsShellActions,
            onChange: onChange
        )
    }

    private var actionValue: some View {
        AutomationActionValueView(
            action: action,
            allowsShellActions: allowsShellActions,
            displayTargets: displayTargets,
            workspaceProfiles: workspaceProfiles,
            inputProfiles: inputProfiles,
            inputTitle: inputTitle,
            windowLayouts: windowLayouts,
            customSnapPresets: customSnapPresets,
            scaleOptions: scaleOptions,
            displayPresets: displayPresets,
            onChange: onChange
        )
    }

    private var removeButton: some View {
        Button(role: .destructive, action: onRemove) {
            Image(systemName: "minus.circle")
        }
        .buttonStyle(.glass)
    }
}

private struct AutomationActionKindPicker: View {
    let action: AutomationAction
    let allowsShellActions: Bool
    let onChange: (AutomationAction) -> Void

    var body: some View {
        Picker(
            L10n.string("automation.action", "Aktion"),
            selection: Binding(
                get: { action.kind },
                set: { onChange(AutomationAction.defaultAction(for: $0)) }
            )
        ) {
            ForEach(AutomationActionKind.allCases.filter { allowsShellActions || !$0.requiresAdvancedMode }) { kind in
                Label(kind.title, systemImage: kind.symbolName).tag(kind)
            }
        }
        .labelsHidden()
        .pickerStyle(.menu)
        .frame(width: 210)
    }
}
