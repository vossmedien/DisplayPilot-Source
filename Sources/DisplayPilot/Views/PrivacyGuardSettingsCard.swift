import SwiftUI

struct PrivacyGuardSettingsCard: View {
    @ObservedObject var store: PrivacyGuardStore
    @ObservedObject var settingsStore: DisplayPilotSettingsStore
    @State private var showsRules = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header
            presentationControls
            Divider()
            protectionControls
            ruleControls
        }
        .padding(12)
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(store.isPresentationModeActive ? Color.green.opacity(0.5) : .clear, lineWidth: 1)
        }
        .accessibilityElement(children: .contain)
    }

    private var header: some View {
        HStack(alignment: .top, spacing: 10) {
            SectionHeader(
                title: L10n.string("privacyGuard.title", "Privacy Guard"),
                systemImage: store.isPresentationModeActive ? "shield.lefthalf.filled.badge.checkmark" : "shield.lefthalf.filled"
            )
            .accessibilityIdentifier("privacy-guard-settings-card")
            Spacer()
            PrivacyGuardStateBadge(isActive: store.isPresentationModeActive)
        }
    }

    private var presentationControls: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .center, spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(L10n.string("privacyGuard.presentation.title", "Präsentationsmodus"))
                        .font(.subheadline.weight(.semibold))
                    Text(presentationDetail)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer()

                if store.isPresentationModeActive {
                    Button(role: .destructive) {
                        store.deactivatePresentationMode()
                    } label: {
                        Label(L10n.string("privacyGuard.presentation.stop", "Beenden"), systemImage: "stop.fill")
                    }
                    .buttonStyle(.glassProminent)
                    .accessibilityIdentifier("privacy-guard-presentation-stop")
                } else {
                    Menu {
                        Button(L10n.string("privacyGuard.presentation.15minutes", "15 Minuten")) {
                            store.activatePresentationMode(duration: 15 * 60)
                        }
                        Button(L10n.string("privacyGuard.presentation.60minutes", "60 Minuten")) {
                            store.activatePresentationMode(duration: 60 * 60)
                        }
                        Button(L10n.string("privacyGuard.presentation.unlimited", "Bis zum Ausschalten")) {
                            store.activatePresentationMode()
                        }
                    } label: {
                        Label(L10n.string("privacyGuard.presentation.start", "Starten"), systemImage: "play.fill")
                    }
                    .menuStyle(.button)
                    .buttonStyle(.glassProminent)
                    .accessibilityIdentifier("privacy-guard-presentation-start")
                }
            }

            Text(L10n.string(
                "privacyGuard.presentation.effect",
                "Fenstervorschauen werden neutralisiert, Zwischenablage-Inhalte verborgen und Aufnahme-, OCR-, Farb- sowie Erweiterungs-Overlays pausiert."
            ))
            .font(.caption2)
            .foregroundStyle(.secondary)
        }
    }

    private var protectionControls: some View {
        VStack(alignment: .leading, spacing: 9) {
            Toggle(
                L10n.string("privacyGuard.enabled", "Sensible Fenster automatisch schützen"),
                isOn: settingBinding(\.isEnabled)
            )
            .toggleStyle(.switch)

            Picker(
                L10n.string("privacyGuard.defaultMode", "Standarddarstellung"),
                selection: settingBinding(\.defaultProtectionMode)
            ) {
                ForEach(PrivacyProtectionMode.allCases) { mode in
                    Text(mode.title).tag(mode)
                }
            }
            .pickerStyle(.segmented)
            .disabled(!store.settings.isEnabled)

            Toggle(
                L10n.string("privacyGuard.builtin.apps", "Passwortmanager und Schlüsselbund"),
                isOn: settingBinding(\.protectsKnownSensitiveApps)
            )
            Toggle(
                L10n.string("privacyGuard.builtin.files", "Sensible Dateinamen wie .env, Secret oder API-Key"),
                isOn: settingBinding(\.protectsSensitiveFileNames)
            )
            Toggle(
                L10n.string("privacyGuard.builtin.terminal", "Terminal- und IDE-Fenster"),
                isOn: settingBinding(\.protectsTerminalAndIDEWindows)
            )
            Toggle(
                L10n.string("privacyGuard.builtin.admin", "Administrative Fenster"),
                isOn: settingBinding(\.protectsAdministrativeWindows)
            )
            .toggleStyle(.switch)
            .disabled(!store.settings.isEnabled)

            temporaryOverrideControl
        }
    }

    @ViewBuilder
    private var temporaryOverrideControl: some View {
        if store.settings.isTemporarilyOverridden() {
            HStack {
                Label(
                    L10n.string("privacyGuard.override.active", "Schutz vorübergehend pausiert"),
                    systemImage: "exclamationmark.shield"
                )
                .font(.caption.weight(.semibold))
                .foregroundStyle(.orange)
                Spacer()
                Button(L10n.string("privacyGuard.override.end", "Jetzt fortsetzen")) {
                    store.endTemporaryOverride()
                }
                .buttonStyle(.glass)
                .controlSize(.small)
            }
        } else {
            Button {
                store.beginTemporaryOverride(duration: 10 * 60)
            } label: {
                Label(
                    L10n.string("privacyGuard.override.start", "Schutz für 10 Minuten pausieren"),
                    systemImage: "pause.circle"
                )
            }
            .buttonStyle(.glass)
            .controlSize(.small)
            .disabled(!store.settings.isEnabled || store.isPresentationModeActive)
        }
    }

    private var ruleControls: some View {
        DisclosureGroup(isExpanded: $showsRules) {
            VStack(alignment: .leading, spacing: 8) {
                ForEach(store.settings.customRules) { rule in
                    PrivacyGuardRuleRow(
                        rule: rule,
                        onChange: { updateRule(id: rule.id, to: $0) },
                        onDelete: { deleteRule(id: rule.id) }
                    )
                }

                if store.settings.customRules.isEmpty {
                    Text(L10n.string("privacyGuard.rules.empty", "Noch keine eigenen Regeln."))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Button {
                    addRule()
                } label: {
                    Label(L10n.string("privacyGuard.rules.add", "Regel hinzufügen"), systemImage: "plus")
                }
                .buttonStyle(.glass)
                .controlSize(.small)
            }
            .padding(.top, 8)
        } label: {
            Text(L10n.string("privacyGuard.rules.title", "Eigene App- und Fensterregeln"))
                .font(.subheadline.weight(.semibold))
        }
    }

    private var presentationDetail: String {
        guard store.isPresentationModeActive else {
            return L10n.string("privacyGuard.presentation.inactive", "Für Bildschirmfreigaben und Präsentationen mit einem Klick absichern.")
        }
        guard let expiresAt = store.settings.presentation.expiresAt else {
            return L10n.string("privacyGuard.presentation.activeUnlimited", "Aktiv, bis du den Modus beendest.")
        }
        return L10n.format(
            "privacyGuard.presentation.activeUntil",
            "Aktiv bis %@.",
            expiresAt.formatted(date: .omitted, time: .shortened)
        )
    }

    private func settingBinding<Value>(_ keyPath: WritableKeyPath<PrivacyGuardSettings, Value>) -> Binding<Value> {
        Binding(
            get: { store.settings[keyPath: keyPath] },
            set: { value in
                settingsStore.updatePrivacyGuardSettings { $0[keyPath: keyPath] = value }
            }
        )
    }

    private func addRule() {
        settingsStore.updatePrivacyGuardSettings { settings in
            settings.customRules.append(PrivacyWindowRule(
                name: L10n.string("privacyGuard.rules.new", "Neue Schutzregel"),
                priority: 100
            ))
        }
    }

    private func updateRule(id: String, to rule: PrivacyWindowRule) {
        settingsStore.updatePrivacyGuardSettings { settings in
            guard let index = settings.customRules.firstIndex(where: { $0.id == id }) else { return }
            settings.customRules[index] = rule
        }
    }

    private func deleteRule(id: String) {
        settingsStore.updatePrivacyGuardSettings { settings in
            settings.customRules.removeAll { $0.id == id }
        }
    }
}
