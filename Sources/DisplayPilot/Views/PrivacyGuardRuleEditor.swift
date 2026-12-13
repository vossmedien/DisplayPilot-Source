import SwiftUI

struct PrivacyGuardStateBadge: View {
    let isActive: Bool

    var body: some View {
        Label(
            isActive
                ? L10n.string("privacyGuard.presentation.active", "Präsentationsmodus aktiv")
                : L10n.string("privacyGuard.ready", "Bereit"),
            systemImage: isActive ? "checkmark.shield.fill" : "shield"
        )
        .font(.caption2.weight(.semibold))
        .foregroundStyle(isActive ? .green : .secondary)
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(.regularMaterial, in: Capsule())
        .accessibilityIdentifier("privacy-guard-state")
    }
}

struct PrivacyGuardRuleRow: View {
    let rule: PrivacyWindowRule
    let onChange: (PrivacyWindowRule) -> Void
    let onDelete: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack {
                Toggle("", isOn: binding(\.isEnabled)).labelsHidden()
                TextField(L10n.string("privacyGuard.rule.name", "Regelname"), text: binding(\.name))
                Stepper(value: binding(\.priority), in: -1_000...1_000, step: 10) {
                    Text(L10n.format("privacyGuard.rule.priority", "Priorität %d", rule.priority))
                        .font(.caption)
                }
                Button(role: .destructive, action: onDelete) { Image(systemName: "trash") }
                    .buttonStyle(.glass)
                    .help(L10n.string("privacyGuard.rule.delete", "Regel löschen"))
            }

            HStack(spacing: 8) {
                TextField(
                    L10n.string("privacyGuard.rule.bundleIDs", "Bundle-IDs, kommagetrennt"),
                    text: bundleIdentifiersBinding
                )
                TextField(
                    L10n.string("privacyGuard.rule.titleRegex", "Fenstertitel als regulärer Ausdruck"),
                    text: optionalStringBinding(\.titlePattern)
                )
            }

            HStack(spacing: 8) {
                Picker("", selection: binding(\.disposition)) {
                    Text(L10n.string("privacyGuard.rule.protect", "Schützen")).tag(PrivacyRuleDisposition.protect)
                    Text(L10n.string("privacyGuard.rule.allow", "Erlauben")).tag(PrivacyRuleDisposition.allow)
                }
                .labelsHidden()
                .frame(maxWidth: 160)

                if rule.disposition == .protect {
                    Picker("", selection: binding(\.protectionMode)) {
                        ForEach(PrivacyProtectionMode.allCases) { mode in Text(mode.title).tag(mode) }
                    }
                    .labelsHidden()
                    .frame(maxWidth: 180)
                }

                Spacer()
                if !isTitlePatternValid {
                    Label(
                        L10n.string("privacyGuard.rule.invalidRegex", "Ungültiger Ausdruck"),
                        systemImage: "exclamationmark.triangle"
                    )
                    .font(.caption2)
                    .foregroundStyle(.orange)
                }
            }
        }
        .textFieldStyle(.roundedBorder)
        .padding(9)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
    }

    private var bundleIdentifiersBinding: Binding<String> {
        Binding(
            get: { rule.bundleIdentifiers.joined(separator: ", ") },
            set: { value in
                var next = rule
                next.bundleIdentifiers = value.split(separator: ",").map(String.init)
                onChange(next)
            }
        )
    }

    private var isTitlePatternValid: Bool {
        guard let value = rule.titlePattern, !value.isEmpty else { return true }
        return (try? NSRegularExpression(pattern: value)) != nil
    }

    private func binding<Value>(_ keyPath: WritableKeyPath<PrivacyWindowRule, Value>) -> Binding<Value> {
        Binding(
            get: { rule[keyPath: keyPath] },
            set: { value in
                var next = rule
                next[keyPath: keyPath] = value
                onChange(next)
            }
        )
    }

    private func optionalStringBinding(_ keyPath: WritableKeyPath<PrivacyWindowRule, String?>) -> Binding<String> {
        Binding(
            get: { rule[keyPath: keyPath] ?? "" },
            set: { value in
                var next = rule
                next[keyPath: keyPath] = value.isEmpty ? nil : value
                onChange(next)
            }
        )
    }
}

extension PrivacyProtectionMode {
    var title: String {
        switch self {
        case .hidden:
            L10n.string("privacyGuard.mode.hidden", "Ausblenden")
        case .icon:
            L10n.string("privacyGuard.mode.icon", "Nur App-Symbol")
        case .blurred:
            L10n.string("privacyGuard.mode.blurred", "Neutral verdecken")
        }
    }
}
