import SwiftUI

extension PermissionWizardView {
    var header: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: "checkmark.shield.fill")
                    .font(.system(size: 24, weight: .semibold))
                    .foregroundStyle(.tint)
                    .frame(width: 38, height: 38)
                    .background(.tint.opacity(0.12), in: RoundedRectangle(cornerRadius: 9))

                VStack(alignment: .leading, spacing: 3) {
                    Text(wizardTitle)
                        .font(.title3.weight(.semibold))
                        .accessibilityIdentifier("permission-wizard")
                    Text(pageCounterTitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Spacer()

                Button {
                    dismiss()
                } label: {
                    Image(systemName: "xmark")
                }
                .buttonStyle(.borderless)
                .help(L10n.string("common.close", "Schließen"))
                .accessibilityLabel(L10n.string("common.close", "Schließen"))
                .accessibilityIdentifier("permission-wizard-close")
            }

            ProgressView(value: progress)
                .progressViewStyle(.linear)
                .accessibilityLabel(L10n.string("permission.wizard.progress.label", "Fortschritt"))
                .accessibilityValue(pageCounterTitle)
        }
        .padding(20)
    }

    var footer: some View {
        HStack(spacing: 10) {
            Button {
                pageIndex = max(0, pageIndex - 1)
            } label: {
                Label(L10n.string("common.back", "Zurück"), systemImage: "chevron.left")
            }
            .buttonStyle(.glass)
            .disabled(pageIndex == 0)
            .accessibilityIdentifier("permission-wizard-back")

            Button {
                refresh()
            } label: {
                Label(L10n.string("common.refresh", "Aktualisieren"), systemImage: "arrow.clockwise")
            }
            .buttonStyle(.glass)
            .accessibilityIdentifier("permission-wizard-refresh")

            Spacer()

            if case .permission(let kind) = currentPage {
                Button {
                    permissionStore.request(kind, inputSwitchStore: inputSwitchStore)
                    refresh()
                } label: {
                    Label(permissionActionTitle(for: kind), systemImage: "arrow.up.forward.app")
                }
                .buttonStyle(.glassProminent)
                .accessibilityHint(kind.recoveryGuidance(for: item(for: kind)?.state ?? .unknown).actionHint)
                .accessibilityIdentifier("permission-wizard-request-\(kind.rawValue)")
            }

            Button {
                if pageIndex == pages.count - 1 {
                    dismiss()
                } else {
                    pageIndex += 1
                }
            } label: {
                Label(
                    pageIndex == pages.count - 1
                        ? L10n.string("common.done", "Fertig")
                        : L10n.string("common.continue", "Weiter"),
                    systemImage: pageIndex == pages.count - 1 ? "checkmark" : "chevron.right"
                )
            }
            .buttonStyle(.glassProminent)
            .accessibilityIdentifier("permission-wizard-continue")
        }
        .padding(16)
    }

    var wizardTitle: String {
        if let featureTitle = plan.featureTitle {
            return L10n.format("permission.wizard.feature.title", "%@ einrichten", featureTitle)
        }
        return L10n.string("permission.wizard.title", "Berechtigungsassistent")
    }

    var introductionDetail: String {
        if let featureTitle = plan.featureTitle {
            return L10n.format(
                "permission.wizard.feature.detail",
                "Für %@ werden die folgenden macOS-Freigaben benötigt. Du entscheidest jeden Schritt selbst.",
                featureTitle
            )
        }
        return L10n.string(
            "permission.wizard.intro.detail",
            "Hier siehst du alle von DisplayPilot verwendeten Freigaben. Aktiviere nur die Funktionen, die du tatsächlich verwenden möchtest."
        )
    }

    var pageCounterTitle: String {
        L10n.format(
            "permission.wizard.progress",
            "Schritt %d von %d",
            pageIndex + 1,
            pages.count
        )
    }

    func permissionActionTitle(for kind: PermissionKind) -> String {
        if kind == .microphone || kind == .camera {
            return L10n.string("permission.wizard.openSettings", "Systemeinstellungen öffnen")
        }
        let state = item(for: kind)?.state ?? .unknown
        if state == .granted || state == .systemManaged || state == .unknown {
            return L10n.string("permission.wizard.openSettings", "Systemeinstellungen öffnen")
        }
        return L10n.string("permission.wizard.allow", "Zugriff erlauben")
    }

    func stepHint(for kind: PermissionKind) -> String {
        switch kind {
        case .microphone, .camera:
            L10n.string(
                "permission.wizard.stepHint.recorderMedia",
                "Die Freigabe wird ausschließlich beim bewussten Aktivieren der jeweiligen Recorder-Spur angefragt. Hier kannst du nur den macOS-Bereich prüfen."
            )
        case .accessibility, .inputMonitoring, .screenRecording, .speechRecognition:
            L10n.string(
                "permission.wizard.stepHint.privacy",
                "Klicke auf „Zugriff erlauben“. macOS zeigt die Systemabfrage und öffnet bei Bedarf direkt den passenden Datenschutzbereich."
            )
        case .loginItems:
            L10n.string(
                "permission.wizard.stepHint.loginItems",
                "DisplayPilot öffnet „Allgemein > Anmeldeobjekte & Erweiterungen“, damit du die Freigabe dort prüfen kannst."
            )
        case .localNetwork:
            L10n.string(
                "permission.wizard.stepHint.localNetwork",
                "macOS fragt den Zugriff erst beim ersten Netzwerkzugriff ab. Der Assistent öffnet den Bereich zum späteren Prüfen."
            )
        }
    }

    func item(for kind: PermissionKind) -> PermissionItem? {
        permissionStore.items.first { $0.kind == kind }
    }

    func refresh() {
        permissionStore.refresh(inputSwitchStore: inputSwitchStore)
        let states = Dictionary(uniqueKeysWithValues: permissionStore.items.map { ($0.kind, $0.state) })
        if !lastStates.isEmpty, states != lastStates {
            onStatusChanged()
        }
        lastStates = states
    }

    func color(for state: PermissionGrantState) -> Color {
        switch state {
        case .granted:
            .green
        case .missing:
            .orange
        case .needsApproval:
            .yellow
        case .systemManaged:
            .blue
        case .unknown:
            .secondary
        }
    }
}
