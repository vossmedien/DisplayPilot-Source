import SwiftUI

extension WorkspaceProfileSettingsSection {
    var intro: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader(
                title: L10n.string("workspace.overview.title", "Gespeicherte Setups"),
                systemImage: "rectangle.connected.to.line.below"
            )

            Text(L10n.string(
                "workspace.builder.explanation",
                "Ein Workspace ist dein gespeichertes Setup für Arbeitsplatz, Monitor-Inputs, Helligkeit, Skalierung, Fenster, Wachhalten und Automationen."
            ))
            .font(.caption)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.bottom, 2)
    }

    func saveCurrentWorkspace() {
        workspaceProfileStore.addProfile(kind: .thisMac)
        captureWorkspaceBundle()
        editingProfileID = nil

        if let profile = workspaceProfileStore.selectedProfile {
            workspaceProfileStore.lastMessage = L10n.format(
                "workspace.builder.savedCurrent",
                "%@ aus aktuellem Setup gespeichert.",
                profile.name
            )
        }
    }

    @ViewBuilder
    var problemStates: some View {
        if dimmingStore.displays.filter({ !$0.isBuiltIn }).isEmpty {
            WorkspaceBuilderNotice(
                systemImage: "display",
                title: L10n.string("workspace.builder.problem.noExternal", "Nur das MacBook-Display ist verbunden"),
                detail: L10n.string(
                    "workspace.builder.problem.noExternal.detail",
                    "Du kannst trotzdem MacBook-Skalierung, Helligkeit, Fenster und Wachhalten speichern. Externe Display-Inputs erscheinen erst, wenn Monitore verbunden sind."
                )
            )
        }

        if permissionStore.items.first(where: { $0.kind == .accessibility })?.isGranted == false {
            WorkspaceBuilderNotice(
                systemImage: "hand.raised",
                title: L10n.string("workspace.builder.problem.accessibility", "Fensterfunktionen benötigen Bedienungshilfen"),
                detail: L10n.string(
                    "workspace.builder.problem.accessibility.detail",
                    "Fensterlayouts können erst zuverlässig gespeichert oder wiederhergestellt werden, wenn DisplayPilot Zugriff auf Bedienungshilfen hat."
                )
            )
        }
    }
}
