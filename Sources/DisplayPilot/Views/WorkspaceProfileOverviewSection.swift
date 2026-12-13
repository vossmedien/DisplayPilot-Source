import SwiftUI

extension WorkspaceProfileSettingsSection {
    var profileOverview: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(L10n.string("workspace.builder.profiles", "Workspace-Profile"))
                    .font(.headline.weight(.semibold))

                Spacer()

                Button {
                    saveCurrentWorkspace()
                } label: {
                    Label(
                        L10n.string("workspace.builder.saveCurrent", "Aktuellen Arbeitsplatz speichern"),
                        systemImage: "plus"
                    )
                }
                .buttonStyle(.glass)
                .disabled(windowLayoutStore.isWorking)
            }

            VStack(spacing: 0) {
                ForEach(workspaceProfileStore.profiles) { profile in
                    WorkspaceProfileCompactRow(
                        profile: profile,
                        isActive: workspaceProfileStore.activeProfileID == profile.id,
                        summary: WorkspaceBuilderProfileSummary(profile: profile),
                        isApplyDisabled: isApplyDisabled,
                        onApply: { apply(profile) },
                        onEdit: {
                            workspaceProfileStore.selectedProfileID = profile.id
                            editingProfileID = profile.id
                            workspaceProfileStore.clearStatus()
                        }
                    )

                    if profile.id != workspaceProfileStore.profiles.last?.id {
                        Divider().padding(.leading, 42)
                    }
                }
            }
            .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .stroke(.primary.opacity(0.08), lineWidth: 0.5)
            }
        }
    }

}

private struct WorkspaceProfileCompactRow: View {
    let profile: WorkspaceProfile
    let isActive: Bool
    let summary: WorkspaceBuilderProfileSummary
    let isApplyDisabled: Bool
    let onApply: () -> Void
    let onEdit: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: profile.systemImage)
                .font(.system(size: 18, weight: .semibold))
                .frame(width: 26)

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(profile.name).font(.subheadline.weight(.semibold)).lineLimit(1)
                    if isActive {
                        Label(L10n.string("workspace.builder.profile.active", "Aktiv"), systemImage: "checkmark.circle.fill")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.green)
                    }
                }
                Text(summary.changeSummary)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            Spacer(minLength: 12)

            Button(action: onApply) {
                Label(L10n.string("workspace.apply", "Workspace anwenden"), systemImage: "play.fill")
            }
            .buttonStyle(.glass)
            .disabled(isApplyDisabled || !summary.isCompleteEnoughToApply)

            Button(action: onEdit) {
                Image(systemName: "slider.horizontal.3")
            }
            .buttonStyle(.glass)
            .help(L10n.string("workspace.edit", "Workspace bearbeiten"))
        }
        .padding(10)
    }
}
