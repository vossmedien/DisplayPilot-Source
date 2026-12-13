import SwiftUI

struct PermissionsSettingsSection: View {
    @ObservedObject var permissionStore: PermissionStore
    @ObservedObject var privacyGuardStore: PrivacyGuardStore
    @ObservedObject var settingsStore: DisplayPilotSettingsStore
    @ObservedObject var launchAtLoginStore: LaunchAtLoginStore
    @ObservedObject var inputSwitchStore: InputSwitchStore
    @State private var showsPermissionWizard = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            PrivacyGuardSettingsCard(
                store: privacyGuardStore,
                settingsStore: settingsStore
            )

            HStack {
                SectionHeader(
                    title: L10n.string("permission.title", "Berechtigungen"),
                    systemImage: "checkmark.shield"
                )
                .accessibilityIdentifier("permissions-settings-section")

                Spacer()

                Button {
                    showsPermissionWizard = true
                } label: {
                    Label(
                        L10n.string("permission.wizard.start", "Assistent starten"),
                        systemImage: "wand.and.stars"
                    )
                }
                .buttonStyle(.glassProminent)

                Button {
                    refresh()
                } label: {
                    Label(L10n.string("common.refresh", "Aktualisieren"), systemImage: "arrow.clockwise")
                }
                .buttonStyle(.glass)
            }

            Text(L10n.string(
                "permission.detail",
                "DisplayPilot erklärt, welche Funktionen eine Freigabe benötigen und wie du fehlenden Zugriff sicher wiederherstellst."
            ))
            .font(.caption)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)

            VStack(spacing: 8) {
                ForEach(permissionStore.items) { item in
                    PermissionRow(
                        item: item,
                        usages: DisplayPilotFeatureCatalog.permissionUsages(
                            for: item.kind,
                            settings: settingsStore.settings,
                            context: DisplayPilotPermissionUsageContext(
                                launchAtLoginEnabled: launchAtLoginStore.isEnabled
                            )
                        )
                    ) {
                        permissionStore.request(item.kind, inputSwitchStore: inputSwitchStore)
                        launchAtLoginStore.refresh()
                    }
                }
            }

            if let error = permissionStore.lastError {
                StatusMessageView(message: error, style: .error)
            }
        }
        .padding(12)
        .displayPilotAccessibleSurface(cornerRadius: 12)
        .onAppear(perform: refresh)
        .sheet(isPresented: $showsPermissionWizard) {
            PermissionWizardView(
                permissionStore: permissionStore,
                inputSwitchStore: inputSwitchStore,
                onStatusChanged: refresh
            )
        }
    }

    private func refresh() {
        launchAtLoginStore.refresh()
        permissionStore.refresh(inputSwitchStore: inputSwitchStore)
    }
}

private struct PermissionRow: View {
    let item: PermissionItem
    let usages: [DisplayPilotFeaturePermissionUsage]
    let onRequest: () -> Void

    @State private var showsRecovery = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: item.kind.systemImage)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(stateColor)
                    .frame(width: 22)
                    .accessibilityIdentifier("permission-row-\(item.kind.rawValue)")

                VStack(alignment: .leading, spacing: 3) {
                    titleAndBadges

                    Text(item.kind.detail)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)

                    permissionUsage

                    Text(guidance.status)
                        .font(.caption)
                        .foregroundStyle(showsAttention ? .orange : .secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Spacer()

                Button(action: onRequest) {
                    Label(actionTitle, systemImage: actionSystemImage)
                }
                .buttonStyle(.glass)
                .controlSize(.small)
                .fixedSize()
                .accessibilityHint(guidance.actionHint)
                .accessibilityIdentifier("permission-action-\(item.kind.rawValue)")
            }

            if !guidance.steps.isEmpty {
                DisclosureGroup(isExpanded: $showsRecovery) {
                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(Array(guidance.steps.enumerated()), id: \.offset) { index, step in
                            Text("\(index + 1). \(step)")
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .padding(.top, 4)
                } label: {
                    Text(L10n.string("permission.recovery.title", "So geht es weiter"))
                        .font(.caption.weight(.semibold))
                }
                .font(.caption)
                .accessibilityIdentifier("permission-recovery-\(item.kind.rawValue)")
            }
        }
        .padding(10)
        .displayPilotAccessibleSurface(cornerRadius: 10, accent: stateColor)
        .accessibilityElement(children: .contain)
    }

    private var titleAndBadges: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) {
                permissionTitle
                badgeViews
            }

            VStack(alignment: .leading, spacing: 5) {
                permissionTitle
                HStack(spacing: 6) {
                    badgeViews
                }
            }
        }
    }

    private var permissionTitle: some View {
        Text(item.kind.title)
            .font(.subheadline.weight(.semibold))
            .fixedSize(horizontal: false, vertical: true)
    }

    @ViewBuilder
    private var badgeViews: some View {
        PermissionStateBadge(state: item.state)

        if item.kind.isOptionalRecorderPermission {
            Text(L10n.string("permission.optional", "Optional"))
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(.quaternary, in: Capsule())
                .fixedSize()
                .accessibilityLabel(L10n.string("permission.optional", "Optional"))
        }

        if item.isGranted, usages.isEmpty {
            Text(L10n.string("permission.unused.badge", "Möglicherweise ungenutzt"))
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.orange)
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(.orange.opacity(0.12), in: Capsule())
                .fixedSize()
        }
    }

    @ViewBuilder
    private var permissionUsage: some View {
        if usages.isEmpty {
            Label(
                item.isGranted
                    ? L10n.string(
                        "permission.unused.detail",
                        "Keine aktivierte Funktion deklariert diese Freigabe derzeit. DisplayPilot kann sie nicht selbst widerrufen."
                    )
                    : L10n.string(
                        "permission.usage.none",
                        "Keine aktivierte Funktion benötigt diese Freigabe derzeit."
                    ),
                systemImage: item.isGranted ? "exclamationmark.shield" : "checklist"
            )
            .font(.caption2)
            .foregroundStyle(item.isGranted ? .orange : .secondary)
            .fixedSize(horizontal: false, vertical: true)
        } else {
            VStack(alignment: .leading, spacing: 3) {
                Label(
                    L10n.string("permission.usage.active", "Von aktivierten Funktionen verwendet"),
                    systemImage: "checklist"
                )
                .font(.caption2.weight(.semibold))
                ForEach(usages) { usage in
                    Text("• \(usage.featureTitle) · \(usage.scope.title)")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .foregroundStyle(.secondary)
        }
    }

    private var guidance: PermissionRecoveryGuidance {
        item.kind.recoveryGuidance(for: item.state)
    }

    private var actionTitle: String {
        switch item.kind {
        case .microphone, .camera:
            L10n.string("permission.open", "Öffnen")
        case .accessibility, .inputMonitoring, .screenRecording, .speechRecognition:
            item.isGranted
                ? L10n.string("permission.open", "Öffnen")
                : L10n.string("permission.request", "Anfragen")
        case .loginItems, .localNetwork:
            L10n.string("permission.open", "Öffnen")
        }
    }

    private var actionSystemImage: String {
        switch item.kind {
        case .accessibility, .inputMonitoring, .screenRecording,
             .microphone, .camera, .speechRecognition:
            item.isGranted ? "gearshape" : "hand.tap"
        case .loginItems, .localNetwork:
            "gearshape"
        }
    }

    private var stateColor: Color {
        switch item.state {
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

    private var showsAttention: Bool {
        switch item.state {
        case .missing, .needsApproval:
            true
        case .granted, .systemManaged, .unknown:
            false
        }
    }
}
