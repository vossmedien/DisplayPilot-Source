import SwiftUI

extension PermissionWizardView {
    @ViewBuilder
    var pageContent: some View {
        ScrollView {
            Group {
                switch currentPage {
                case .introduction:
                    introduction
                case .permission(let kind):
                    permissionPage(kind)
                case .summary:
                    summary
                }
            }
            .padding(24)
            .frame(maxWidth: .infinity, alignment: .topLeading)
        }
    }

    var introduction: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text(L10n.string(
                "permission.wizard.intro.title",
                "DisplayPilot führt dich durch die macOS-Freigaben"
            ))
            .font(.title2.weight(.semibold))

            Text(introductionDetail)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            VStack(spacing: 8) {
                ForEach(plan.permissions) { kind in
                    HStack(spacing: 10) {
                        Image(systemName: kind.systemImage)
                            .foregroundStyle(color(for: item(for: kind)?.state ?? .unknown))
                            .frame(width: 24)
                        Text(kind.title)
                            .font(.subheadline.weight(.medium))
                        Spacer()
                        PermissionStateBadge(state: item(for: kind)?.state ?? .unknown)
                    }
                    .padding(10)
                    .displayPilotAccessibleSurface(cornerRadius: 9)
                }
            }

            Label(
                L10n.string(
                    "permission.wizard.intro.privacy",
                    "DisplayPilot kann Schalter nicht selbst setzen. Jeder Schritt öffnet ausschließlich den offiziellen macOS-Dialog oder den passenden Systemeinstellungsbereich."
                ),
                systemImage: "lock.shield"
            )
            .font(.caption)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    func permissionPage(_ kind: PermissionKind) -> some View {
        let permissionItem = item(for: kind)
        let state = permissionItem?.state ?? .unknown
        let guidance = kind.recoveryGuidance(for: state)
        return VStack(alignment: .leading, spacing: 18) {
            HStack(alignment: .top, spacing: 14) {
                Image(systemName: kind.systemImage)
                    .font(.system(size: 28, weight: .semibold))
                    .foregroundStyle(color(for: permissionItem?.state ?? .unknown))
                    .frame(width: 52, height: 52)
                    .displayPilotAccessibleSurface(cornerRadius: 12)

                VStack(alignment: .leading, spacing: 5) {
                    HStack(spacing: 8) {
                        Text(kind.title)
                            .font(.title2.weight(.semibold))
                        PermissionStateBadge(state: permissionItem?.state ?? .unknown)
                    }
                    Text(kind.detail)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            VStack(alignment: .leading, spacing: 9) {
                Label(
                    L10n.string("permission.wizard.features", "Dafür wird diese Freigabe verwendet"),
                    systemImage: "checklist"
                )
                .font(.headline)

                ForEach(kind.affectedFeatures, id: \.self) { feature in
                    Label(feature, systemImage: "checkmark.circle")
                        .font(.subheadline)
                }
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .displayPilotAccessibleSurface(cornerRadius: 11)

            VStack(alignment: .leading, spacing: 8) {
                Label(
                    guidance.status,
                    systemImage: state.needsWizardAttention
                        ? "exclamationmark.shield"
                        : "checkmark.shield"
                )
                .font(.subheadline.weight(.medium))
                .fixedSize(horizontal: false, vertical: true)

                ForEach(Array(guidance.steps.enumerated()), id: \.offset) { index, step in
                    Text("\(index + 1). \(step)")
                        .font(.caption)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .displayPilotAccessibleSurface(
                cornerRadius: 11,
                accent: state.needsWizardAttention ? .orange : .green
            )
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("permission-wizard-guidance-\(kind.rawValue)")

            Label(stepHint(for: kind), systemImage: "arrow.up.forward.app")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    var summary: some View {
        let unresolved = plan.permissions.compactMap(item(for:)).filter {
            $0.state.needsWizardAttention
        }

        return VStack(alignment: .leading, spacing: 18) {
            Image(systemName: unresolved.isEmpty ? "checkmark.seal.fill" : "exclamationmark.shield.fill")
                .font(.system(size: 42))
                .foregroundStyle(unresolved.isEmpty ? .green : .orange)

            Text(unresolved.isEmpty
                ? L10n.string("permission.wizard.summary.ready", "Die benötigten Freigaben sind eingerichtet")
                : L10n.string("permission.wizard.summary.open", "Einige Freigaben sind noch offen"))
                .font(.title2.weight(.semibold))

            Text(unresolved.isEmpty
                ? L10n.string(
                    "permission.wizard.summary.ready.detail",
                    "DisplayPilot prüft die Zustände weiter automatisch und startet betroffene Funktionen, sobald macOS den Zugriff bestätigt."
                )
                : L10n.string(
                    "permission.wizard.summary.open.detail",
                    "Du kannst den Assistenten schließen und später fortsetzen. DisplayPilot erkennt neue Freigaben nach der Rückkehr automatisch."
                ))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            VStack(spacing: 8) {
                ForEach(plan.permissions) { kind in
                    HStack {
                        Label(kind.title, systemImage: kind.systemImage)
                        Spacer()
                        PermissionStateBadge(state: item(for: kind)?.state ?? .unknown)
                    }
                    .padding(10)
                    .displayPilotAccessibleSurface(cornerRadius: 9)
                }
            }
        }
    }
}
