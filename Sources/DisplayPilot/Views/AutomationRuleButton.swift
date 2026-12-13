import SwiftUI

struct AutomationRuleButton: View {
    let rule: AutomationRule
    let isSelected: Bool
    let onSelect: () -> Void
    let hasShortcutConflict: Bool
    @Binding var isEnabled: Bool
    @State private var isHovering = false

    var body: some View {
        Button(action: onSelect) {
            HStack(spacing: 8) {
                Toggle("", isOn: $isEnabled)
                    .labelsHidden()
                    .toggleStyle(.checkbox)

                Image(systemName: rule.trigger.kind.symbolName)
                    .frame(width: 18)

                VStack(alignment: .leading, spacing: 1) {
                    Text(rule.name)
                        .font(.caption.weight(.semibold))
                        .lineLimit(1)
                    Text(rule.trigger.title)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                Spacer()

                if hasShortcutConflict {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.caption2)
                        .foregroundStyle(.orange)
                        .help(L10n.string(
                            "automation.shortcut.conflict.ruleHelp",
                            "Diese aktive Automation hat einen Shortcut-Konflikt und wird nicht registriert."
                        ))
                }

                if isSelected {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.caption)
                        .foregroundStyle(.green)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 8)
            .padding(.vertical, 7)
            .background(rowBackground, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { isHovering = $0 }
        .accessibilityLabel(rule.name)
    }

    private var rowBackground: AnyShapeStyle {
        if isSelected {
            return AnyShapeStyle(.selection.opacity(0.22))
        }
        if isHovering {
            return AnyShapeStyle(.primary.opacity(0.08))
        }
        return AnyShapeStyle(.clear)
    }
}
