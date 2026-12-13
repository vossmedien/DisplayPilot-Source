import SwiftUI

extension AutomationSettingsSection {
    var templateQuickStart: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(L10n.string("automation.templates.quickStart", "Schnellstart"), systemImage: "sparkles")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
                .lineLimit(1)

            LazyVGrid(
                columns: [GridItem(.adaptive(minimum: 220), spacing: 8)],
                alignment: .leading,
                spacing: 8
            ) {
                Button {
                    automationStore.addWorkspaceAutomationTemplates()
                } label: {
                    Label(
                        L10n.string("automation.templates.workspace", "Workspace-Automationen"),
                        systemImage: "rectangle.connected.to.line.below"
                    )
                }
                .buttonStyle(.glass)
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)

                if let profile = workspaceProfileStore.selectedProfile {
                    Button {
                        automationStore.addWorkspaceAutomationTemplates(for: profile)
                    } label: {
                        Label(
                            L10n.string("automation.templates.selectedWorkspace", "Aktueller Workspace"),
                            systemImage: profile.systemImage
                        )
                    }
                    .buttonStyle(.glass)
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }

                Button {
                    automationStore.addWindowSnapShortcutTemplates()
                } label: {
                    Label(
                        L10n.string("automation.templates.windowSnap", "Fenster-Snap-Shortcuts"),
                        systemImage: "rectangle.split.2x2"
                    )
                }
                .buttonStyle(.glass)
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)

                Button {
                    automationStore.addWindowFocusAutomationTemplates()
                } label: {
                    Label(
                        L10n.string("automation.templates.windowFocus", "Fenster-Fokus"),
                        systemImage: "macwindow.badge.plus"
                    )
                }
                .buttonStyle(.glass)
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .font(.caption)
    }

    var header: some View {
        VStack(alignment: .leading, spacing: 10) {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .center, spacing: 12) {
                    automationHeaderTitle
                    Spacer(minLength: 12)
                    advancedModeToggle
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                VStack(alignment: .leading, spacing: 8) {
                    automationHeaderTitle
                    advancedModeToggle
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            LazyVGrid(
                columns: [GridItem(.adaptive(minimum: 150), spacing: 8)],
                alignment: .leading,
                spacing: 8
            ) {
                Button {
                    importRules()
                } label: {
                    Label(L10n.string("automation.import", "Importieren"), systemImage: "square.and.arrow.down")
                }
                .buttonStyle(.glass)
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
                .help(L10n.string("automation.import.help", "Automationen aus einer JSON-Datei importieren."))

                Button {
                    exportRules()
                } label: {
                    Label(L10n.string("automation.export", "Exportieren"), systemImage: "square.and.arrow.up")
                }
                .buttonStyle(.glass)
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
                .disabled(automationStore.rules.isEmpty)
                .help(L10n.string("automation.export.help", "Automationen als JSON-Datei sichern."))

                Menu {
                    Button {
                        automationStore.addWorkspaceAutomationTemplates()
                    } label: {
                        Label(
                            L10n.string("automation.templates.workspace", "Workspace-Automationen"),
                            systemImage: "rectangle.connected.to.line.below"
                        )
                    }

                    Button {
                        automationStore.addWindowSnapShortcutTemplates()
                    } label: {
                        Label(
                            L10n.string("automation.templates.windowSnap", "Fenster-Snap-Shortcuts"),
                            systemImage: "rectangle.split.2x2"
                        )
                    }

                    Button {
                        automationStore.addWindowFocusAutomationTemplates()
                    } label: {
                        Label(
                            L10n.string("automation.templates.windowFocus", "Fenster-Fokus"),
                            systemImage: "macwindow.badge.plus"
                        )
                    }
                } label: {
                    Label(L10n.string("automation.templates", "Vorlagen"), systemImage: "sparkles")
                }
                .menuStyle(.button)
                .buttonStyle(.glass)
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
                .help(L10n.string(
                    "automation.templates.help",
                    "Fügt vorkonfigurierte, deaktivierte Automationsvorlagen hinzu."
                ))

                Button {
                    automationStore.addRule()
                } label: {
                    Label(L10n.string("automation.add", "Regel hinzufügen"), systemImage: "plus")
                }
                .buttonStyle(.glass)
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    private var automationHeaderTitle: some View {
        SectionHeader(
            title: L10n.string("automation.title", "Automationen"),
            systemImage: "bolt.badge.automatic"
        )
        .lineLimit(1)
        .fixedSize(horizontal: true, vertical: false)
    }

    private var advancedModeToggle: some View {
        Toggle(
            L10n.string("automation.advanced", "Erweitert"),
            isOn: Binding(
                get: { automationStore.isAdvancedModeEnabled },
                set: { isEnabled in
                    if isEnabled {
                        showsAdvancedModeWarning = true
                    } else {
                        automationStore.setAdvancedModeEnabled(false)
                    }
                }
            )
        )
        .toggleStyle(.switch)
        .lineLimit(1)
        .fixedSize(horizontal: true, vertical: false)
        .help(L10n.string(
            "automation.advanced.help",
            "Erlaubt geprüfte Befehlsaktionen. Standardmäßig deaktiviert."
        ))
    }
}
