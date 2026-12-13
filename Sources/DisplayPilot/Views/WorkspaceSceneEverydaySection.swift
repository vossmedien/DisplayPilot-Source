import SwiftUI

struct WorkspaceSceneEverydaySection: View {
    @ObservedObject private var profileStore: WorkspaceProfileStore
    @ObservedObject private var autopilotStore: WorkspaceAutopilotStore
    @ObservedObject private var systemHealthStore: SystemHealthStore

    private let onOpenScenes: () -> Void

    init(
        profileStore: WorkspaceProfileStore,
        autopilotStore: WorkspaceAutopilotStore,
        systemHealthStore: SystemHealthStore,
        onOpenScenes: @escaping () -> Void
    ) {
        self.profileStore = profileStore
        self.autopilotStore = autopilotStore
        self.systemHealthStore = systemHealthStore
        self.onOpenScenes = onOpenScenes
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header
            activeScene
            SystemHealthSummaryView(store: systemHealthStore, surfaceID: "overview")
            lastResult
            quickPlans
            if autopilotStore.previewPlan != nil || autopilotStore.canUndo {
                WorkspaceAutopilotPreviewCard(store: autopilotStore)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("workspaceScenes.everyday.section")
    }

    private var header: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                title
                Spacer(minLength: 12)
                manageButton
            }
            VStack(alignment: .leading, spacing: 8) {
                title
                manageButton
            }
        }
    }

    private var title: some View {
        Label(
            L10n.string("workspace.scene.everyday.title", "Szenen"),
            systemImage: "rectangle.3.group"
        )
        .font(.headline.weight(.semibold))
    }

    private var manageButton: some View {
        Button(action: onOpenScenes) {
            Label(
                L10n.string("workspace.scene.everyday.manage", "Szenen verwalten"),
                systemImage: "slider.horizontal.3"
            )
        }
        .buttonStyle(.glass)
        .accessibilityIdentifier("workspaceScenes.everyday.manage")
    }

    @ViewBuilder
    private var activeScene: some View {
        if let profile = activeProfile {
            sceneStatusCard(
                title: L10n.string("workspace.scene.everyday.active", "Aktive Szene"),
                detail: profile.name,
                systemImage: profile.systemImage,
                tint: .green
            )
            .accessibilityLabel(L10n.format(
                "workspace.scene.everyday.active.accessibility",
                "Aktive Szene: %@",
                profile.name
            ))
        } else {
            sceneStatusCard(
                title: L10n.string("workspace.scene.everyday.inactive", "Keine aktive Szene"),
                detail: L10n.string(
                    "workspace.scene.everyday.inactive.detail",
                    "Bereite zuerst einen Plan vor. DisplayPilot ändert noch nichts."
                ),
                systemImage: "circle.dashed",
                tint: .secondary
            )
        }
    }

    @ViewBuilder
    private var lastResult: some View {
        if let error = autopilotStore.lastError {
            resultCard(
                title: L10n.string("workspace.scene.everyday.lastError", "Letztes Ergebnis: Aufmerksamkeit nötig"),
                detail: error,
                systemImage: "exclamationmark.triangle.fill",
                tint: .red
            )
        } else if let completion = autopilotStore.completion {
            resultCard(
                title: completion.title,
                detail: autopilotStore.lastMessage,
                systemImage: completionSystemImage(completion),
                tint: completionTint(completion)
            )
        } else if let message = autopilotStore.lastMessage {
            resultCard(
                title: L10n.string("workspace.scene.everyday.lastResult", "Letztes Ergebnis"),
                detail: message,
                systemImage: "info.circle.fill",
                tint: .blue
            )
        }
    }

    private var quickPlans: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(L10n.string("workspace.scene.everyday.quickPlan", "Plan vorbereiten"))
                .font(.subheadline.weight(.semibold))

            if profileStore.profiles.isEmpty {
                Text(L10n.string(
                    "workspace.scene.everyday.noProfiles",
                    "Noch keine Szene gespeichert. Öffne die Verwaltung, um eine Szene anzulegen."
                ))
                .font(.caption)
                .foregroundStyle(.secondary)
            } else {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 180), spacing: 8)], spacing: 8) {
                    ForEach(profileStore.profiles) { profile in
                        Button {
                            autopilotStore.prepare(profile)
                        } label: {
                            Label(profile.name, systemImage: profile.systemImage)
                                .lineLimit(2)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .buttonStyle(.glass)
                        .disabled(autopilotStore.isRunning)
                        .accessibilityLabel(L10n.format(
                            "workspace.scene.everyday.prepare.accessibility",
                            "Plan für %@ vorbereiten",
                            profile.name
                        ))
                        .accessibilityIdentifier("workspaceScenes.everyday.prepare.\(profile.id)")
                    }
                }
            }
        }
    }

    private var activeProfile: WorkspaceProfile? {
        guard let id = profileStore.activeProfileID else { return nil }
        return profileStore.profile(withID: id)
    }

    private func sceneStatusCard(
        title: String,
        detail: String,
        systemImage: String,
        tint: Color
    ) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: systemImage)
                .foregroundStyle(tint)
                .frame(width: 20)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.subheadline.weight(.semibold))
                Text(detail).font(.caption).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
        .padding(10)
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("workspaceScenes.everyday.activeStatus")
    }

    private func resultCard(
        title: String,
        detail: String?,
        systemImage: String,
        tint: Color
    ) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: systemImage).foregroundStyle(tint).frame(width: 20)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.subheadline.weight(.semibold))
                if let detail { Text(detail).font(.caption).foregroundStyle(.secondary) }
            }
            Spacer(minLength: 0)
        }
        .padding(10)
        .background(tint.opacity(0.08), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("workspaceScenes.everyday.lastResult")
    }

    private func completionSystemImage(_ completion: WorkspaceSceneCompletion) -> String {
        switch completion {
        case .success: "checkmark.circle.fill"
        case .degraded, .restoreDegraded: "exclamationmark.circle.fill"
        case .failed: "xmark.circle.fill"
        case .cancelled: "stop.circle.fill"
        case .rolledBack: "arrow.uturn.backward.circle.fill"
        }
    }

    private func completionTint(_ completion: WorkspaceSceneCompletion) -> Color {
        switch completion {
        case .success: .green
        case .degraded, .restoreDegraded: .orange
        case .failed: .red
        case .cancelled, .rolledBack: .secondary
        }
    }
}
