import SwiftUI

extension AutomationSettingsSection {
    func triggerKindPicker(_ rule: AutomationRule) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Picker(
                L10n.string("automation.trigger", "Trigger"),
                selection: Binding(
                    get: { rule.trigger.kind },
                    set: { kind in
                        let trigger = AutomationTrigger.defaultTrigger(for: kind)
                        automationStore.updateSelectedRule { rule in
                            rule.trigger = trigger
                            rule.normalizeSystemHealthRuntimePolicy()
                        }
                    }
                )
            ) {
                ForEach(AutomationTriggerKind.allCases) { kind in
                    Label(kind.title, systemImage: kind.symbolName).tag(kind)
                }
            }
            .labelsHidden()
            .pickerStyle(.menu)

            if !rule.systemHealthDemand.isEmpty, !isSystemHealthModuleEnabled {
                Button {
                    enableSystemHealthModule()
                } label: {
                    Label(
                        L10n.string(
                            "automation.systemHealth.enableModule",
                            "Systemzustände ausdrücklich aktivieren"
                        ),
                        systemImage: "gauge.with.dots.needle.50percent"
                    )
                }
                .buttonStyle(.bordered)
                .disabled(!systemHealthProductGateAllowsMutation)
                .help(L10n.string(
                    "automation.systemHealth.enableModule.help",
                    "Aktiviert das Modul bewusst. Das Bearbeiten oder Importieren einer Regel schaltet es nicht automatisch ein."
                ))
            }
        }
    }

    private var systemHealthDescriptor: DisplayPilotFeatureDescriptor? {
        DisplayPilotFeatureCatalog.coreDescriptor(id: .systemHealth)
    }

    private var isSystemHealthModuleEnabled: Bool {
        guard let descriptor = systemHealthDescriptor else { return false }
        return DisplayPilotFeatureCatalog.isConfiguredEnabled(
            descriptor,
            settings: settingsStore.settings
        )
    }

    private var systemHealthProductGateAllowsMutation: Bool {
        guard let descriptor = systemHealthDescriptor else { return false }
        return FeatureToolboxProductGate(
            allowsApplicationRuntime: commercialStateStore.allowsApplicationRuntime,
            allowsProductActions: commercialStateStore.allowsProductActions,
            accessState: commercialStateStore.featureAccessState(for: descriptor)
        ).allowsMutations
    }

    private func enableSystemHealthModule() {
        guard let descriptor = systemHealthDescriptor,
              systemHealthProductGateAllowsMutation
        else { return }
        _ = DisplayPilotFeatureCatalog.setEnabled(
            true,
            descriptor: descriptor,
            settingsStore: settingsStore
        )
    }
}
