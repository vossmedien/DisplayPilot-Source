import SwiftUI

struct ClipboardAppRulesSettingsView: View {
    let rules: [ClipboardAppRule]
    let sourceApplications: [ClipboardSourceApplication]
    let isCleanURLFeatureEnabled: Bool
    let save: (ClipboardAppRule) -> Void
    let delete: (ClipboardAppRule) -> Void

    @State private var isExpanded = false
    @State private var draft: ClipboardAppRule?

    var body: some View {
        DisclosureGroup(isExpanded: $isExpanded) {
            VStack(alignment: .leading, spacing: 10) {
                Text(L10n.string(
                    "clipboard.settings.appRules.detail",
                    "Lege pro App fest, was erfasst wird und wie DisplayPilot dort einfügt. Apps ohne Regel verwenden die globalen Einstellungen."
                ))
                .font(.caption)
                .foregroundStyle(.secondary)

                if rules.isEmpty {
                    ContentUnavailableView(
                        L10n.string("clipboard.settings.appRules.empty", "Noch keine App-Regeln"),
                        systemImage: "app.badge",
                        description: Text(L10n.string(
                            "clipboard.settings.appRules.emptyDetail",
                            "Füge nur Apps hinzu, die vom Standard abweichen sollen."
                        ))
                    )
                    .frame(maxWidth: .infinity, minHeight: 96)
                } else {
                    VStack(spacing: 0) {
                        ForEach(rules) { rule in
                            appRuleRow(rule)
                            if rule.id != rules.last?.id { Divider() }
                        }
                    }
                }

                addRuleMenu
            }
            .padding(.top, 8)
        } label: {
            HStack {
                Label(L10n.string("clipboard.settings.appRules.title", "App-Regeln"), systemImage: "app.badge")
                Spacer()
                if !rules.isEmpty {
                    Text(rules.count.formatted())
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
            }
        }
        .sheet(item: $draft) { rule in
            ClipboardAppRuleEditor(
                rule: rule,
                isCleanURLFeatureEnabled: isCleanURLFeatureEnabled
            ) { updatedRule in
                save(updatedRule)
            }
        }
    }

    private func appRuleRow(_ rule: ClipboardAppRule) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "app.fill")
                .foregroundStyle(.secondary)
                .frame(width: 20)
            VStack(alignment: .leading, spacing: 2) {
                Text(rule.displayName)
                    .lineLimit(1)
                Text(rule.bundleIdentifier)
                    .font(.caption.monospaced())
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 12)
            capabilityIcon(
                enabled: rule.capturesHistory,
                enabledImage: "clock.arrow.circlepath",
                disabledImage: "clock.badge.xmark",
                help: rule.capturesHistory
                    ? L10n.string("clipboard.settings.appRules.historyOn", "Verlauf wird erfasst")
                    : L10n.string("clipboard.settings.appRules.historyOff", "Verlauf wird nicht erfasst")
            )
            capabilityIcon(
                enabled: rule.allowsOCR,
                enabledImage: "text.viewfinder",
                disabledImage: "text.viewfinder",
                help: rule.allowsOCR
                    ? L10n.string("clipboard.settings.appRules.ocrOn", "OCR ist erlaubt")
                    : L10n.string("clipboard.settings.appRules.ocrOff", "OCR ist gesperrt")
            )
            capabilityIcon(
                enabled: rule.allowsTextExpansion,
                enabledImage: "text.insert",
                disabledImage: "text.insert",
                help: rule.allowsTextExpansion
                    ? L10n.string("clipboard.settings.appRules.expansionOn", "Texterweiterung ist erlaubt")
                    : L10n.string("clipboard.settings.appRules.expansionOff", "Texterweiterung ist gesperrt")
            )
            capabilityIcon(
                enabled: rule.allowsSmartPaste && !rule.neverProcessesSmartPaste,
                enabledImage: "text.badge.checkmark",
                disabledImage: "text.badge.xmark",
                help: rule.allowsSmartPaste && !rule.neverProcessesSmartPaste
                    ? L10n.string("clipboard.settings.appRules.smartPasteOn", "Smart Paste ist erlaubt")
                    : L10n.string("clipboard.settings.appRules.smartPasteOff", "Smart Paste ist gesperrt")
            )
            Text(pasteModeTitle(rule.pasteMode))
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .fixedSize()
            Button { draft = rule } label: {
                Image(systemName: "pencil")
            }
            .buttonStyle(.plain)
            .help(L10n.string("common.edit", "Bearbeiten"))
            Button(role: .destructive) { delete(rule) } label: {
                Image(systemName: "trash")
            }
            .buttonStyle(.plain)
            .help(L10n.string("common.delete", "Löschen"))
        }
        .padding(.vertical, 8)
    }

    private func capabilityIcon(
        enabled: Bool,
        enabledImage: String,
        disabledImage: String,
        help: String
    ) -> some View {
        Image(systemName: enabled ? enabledImage : disabledImage)
            .foregroundStyle(enabled ? AnyShapeStyle(.secondary) : AnyShapeStyle(.tertiary))
            .frame(width: 18)
            .opacity(enabled ? 1 : 0.45)
            .help(help)
    }

    private var addRuleMenu: some View {
        Menu {
            let availableApplications = sourceApplications.filter { application in
                !rules.contains { $0.matches(bundleIdentifier: application.bundleIdentifier) }
            }
            if !availableApplications.isEmpty {
                ForEach(availableApplications) { application in
                    Button(application.name) {
                        draft = ClipboardAppRule(
                            bundleIdentifier: application.bundleIdentifier,
                            displayName: application.name
                        )
                    }
                }
                Divider()
            }
            Button(L10n.string("clipboard.settings.appRules.custom", "Andere App …")) {
                draft = ClipboardAppRule(bundleIdentifier: "", displayName: "")
            }
        } label: {
            Label(L10n.string("clipboard.settings.appRules.add", "App-Regel hinzufügen"), systemImage: "plus")
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
    }

    private func pasteModeTitle(_ mode: ClipboardAppPasteMode) -> String {
        switch mode {
        case .inherit: L10n.string("clipboard.appRule.paste.inherit", "Standard")
        case .preserveFormatting: L10n.string("clipboard.appRule.paste.rich", "Formatiert")
        case .plainText: L10n.string("clipboard.appRule.paste.plain", "Reiner Text")
        case .copyOnly: L10n.string("clipboard.appRule.paste.copyOnly", "Nur kopieren")
        }
    }
}
