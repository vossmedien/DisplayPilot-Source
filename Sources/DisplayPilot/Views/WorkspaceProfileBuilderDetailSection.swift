import SwiftUI

extension WorkspaceProfileSettingsSection {
    @ViewBuilder
    var selectedProfileBuilder: some View {
        if let editingProfileID,
           let profile = workspaceProfileStore.profile(withID: editingProfileID) {
            VStack(alignment: .leading, spacing: 14) {
                profileIdentity(profile)
                capturePhase
                reviewPhase(profile)
                applyPhase(profile)
                advancedEditor(profile)
            }
        } else {
            WorkspaceBuilderNotice(
                systemImage: "rectangle.dashed",
                title: L10n.string("workspace.empty", "Kein Profil ausgewählt."),
                detail: L10n.string(
                    "workspace.builder.empty.detail",
                    "Lege ein Workspace-Profil an oder wähle ein vorhandenes Profil aus."
                )
            )
        }
    }

    func profileIdentity(_ profile: WorkspaceProfile) -> some View {
        HStack(spacing: 12) {
            Image(systemName: profile.systemImage)
                .font(.system(size: 24, weight: .semibold))
                .frame(width: 34)

            VStack(alignment: .leading, spacing: 4) {
                TextField(
                    L10n.string("workspace.name", "Profilname"),
                    text: Binding(
                        get: { profile.name },
                        set: { newValue in
                            workspaceProfileStore.updateSelectedProfile { $0.name = newValue }
                        }
                    )
                )
                .font(.title3.weight(.semibold))
                .textFieldStyle(.plain)

                Text(WorkspaceBuilderProfileSummary(profile: profile).changeSummary)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }

            Spacer()

            Button {
                editingProfileID = nil
            } label: {
                Label(L10n.string("common.done", "Fertig"), systemImage: "checkmark")
            }
            .buttonStyle(.glass)
        }
        .padding(14)
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private var capturePhase: some View {
        WorkspaceBuilderPhaseSection(phase: .capture) {
            Button {
                captureWorkspaceBundle()
            } label: {
                Label(
                    L10n.string("workspace.builder.captureAll", "Alles aus aktuellem Setup speichern"),
                    systemImage: "shippingbox"
                )
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(.glass)
            .disabled(windowLayoutStore.isWorking)
            .help(L10n.string(
                "workspace.builder.captureAll.help",
                "Übernimmt Display-Layout, Skalierung, Helligkeit, Power, Fenster, Fensterwechsler, Wachhalten und Automationsvorlagen."
            ))
        }
    }

    private func reviewPhase(_ profile: WorkspaceProfile) -> some View {
        WorkspaceBuilderPhaseSection(phase: .review) {
            LazyVGrid(columns: groupColumns, spacing: 10) {
                displayGroup(profile)
                inputGroup(profile)
                scalingGroup(profile)
                brightnessGroup(profile)
                powerGroup(profile)
                windowsGroup(profile)
                windowSwitcherGroup(profile)
                alwaysAwakeGroup(profile)
                automationGroup(profile)
            }
        }
    }

    private func applyPhase(_ profile: WorkspaceProfile) -> some View {
        let applySummary = WorkspaceBuilderApplySummary(profile: profile)

        return WorkspaceBuilderPhaseSection(phase: .apply) {
            WorkspaceBuilderApplySummaryView(summary: applySummary)

            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) {
                    applyButton(profile, summary: applySummary)
                    automationSetupButton(profile)
                }

                VStack(alignment: .leading, spacing: 8) {
                    applyButton(profile, summary: applySummary)
                    automationSetupButton(profile)
                }
            }
        }
    }

    private func automationSetupButton(_ profile: WorkspaceProfile) -> some View {
        Button {
            addAutomationTemplates(for: profile)
        } label: {
            Label(
                L10n.string("workspace.builder.automationSetup", "Automation einrichten"),
                systemImage: "bolt.badge.automatic"
            )
        }
        .buttonStyle(.glass)
        .help(L10n.string(
            "workspace.builder.automationSetup.help",
            "Legt passende Automationsvorlagen für dieses Workspace-Profil an."
        ))
    }

    private func applyButton(_ profile: WorkspaceProfile, summary: WorkspaceBuilderApplySummary) -> some View {
        Button {
            apply(profile)
        } label: {
            Label(L10n.string("workspace.apply", "Workspace anwenden"), systemImage: "play.fill")
        }
        .buttonStyle(.glass)
        .disabled(isApplyDisabled || !summary.canApply)
        .help(summary.detail)
    }
}
