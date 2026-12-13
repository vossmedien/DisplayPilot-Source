import SwiftUI

struct AutomationOverviewPanel: View {
    let totalRuleCount: Int
    let enabledRuleCount: Int
    let dryRunRuleCount: Int
    let isAdvancedModeEnabled: Bool
    let lastEventSummary: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Label(
                    L10n.string("automation.overview.title", "Regelablauf"),
                    systemImage: "point.topleft.down.curvedto.point.bottomright.up"
                )
                .font(.caption.weight(.semibold))

                Spacer()

                HStack(spacing: 6) {
                    overviewBadge(
                        title: L10n.plural(
                            "automation.overview.rules",
                            count: totalRuleCount,
                            zero: "Keine Regeln",
                            one: "Eine Regel",
                            other: "%d Regeln"
                        ),
                        systemImage: "list.bullet.rectangle",
                        style: .neutral
                    )
                    overviewBadge(
                        title: L10n.plural(
                            "automation.overview.enabled",
                            count: enabledRuleCount,
                            zero: "Keine aktiv",
                            one: "Eine aktiv",
                            other: "%d aktiv"
                        ),
                        systemImage: "checkmark.circle",
                        style: enabledRuleCount > 0 ? .success : .neutral
                    )
                    if dryRunRuleCount > 0 {
                        overviewBadge(
                            title: L10n.plural(
                                "automation.overview.dryRun",
                                count: dryRunRuleCount,
                                zero: "Keine Testläufe",
                                one: "Ein Testlauf",
                                other: "%d Testläufe"
                            ),
                            systemImage: "testtube.2",
                            style: .warning
                        )
                    }
                    overviewBadge(
                        title: isAdvancedModeEnabled
                            ? L10n.string("automation.overview.advancedOn", "Shell aktiv")
                            : L10n.string("automation.overview.advancedOff", "Shell gesperrt"),
                        systemImage: isAdvancedModeEnabled ? "terminal" : "lock",
                        style: isAdvancedModeEnabled ? .warning : .neutral
                    )
                }
            }

            HStack(spacing: 8) {
                stage(
                    title: L10n.string("automation.overview.trigger", "Trigger"),
                    detail: L10n.string("automation.overview.trigger.detail", "Ereignis"),
                    systemImage: "bolt"
                )
                stageSeparator
                stage(
                    title: L10n.string("automation.overview.conditions", "Bedingungen"),
                    detail: L10n.string("automation.overview.conditions.detail", "Prüfung"),
                    systemImage: "checklist"
                )
                stageSeparator
                stage(
                    title: L10n.string("automation.overview.actions", "Aktionen"),
                    detail: L10n.string("automation.overview.actions.detail", "Ausführung"),
                    systemImage: "play"
                )
            }

            if let lastEventSummary {
                Text(L10n.format("automation.overview.lastEvent", "Letztes Ereignis: %@", lastEventSummary))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
            }
        }
    }

    private var stageSeparator: some View {
        Image(systemName: "chevron.right")
            .font(.caption2.weight(.semibold))
            .foregroundStyle(.tertiary)
    }

    private func stage(title: String, detail: String, systemImage: String) -> some View {
        Label {
            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                    .font(.caption.weight(.semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                Text(detail)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        } icon: {
            Image(systemName: systemImage)
                .font(.caption.weight(.semibold))
                .frame(width: 16)
        }
        .labelStyle(.titleAndIcon)
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(.primary.opacity(0.06), in: Capsule())
        .overlay {
            Capsule()
                .stroke(.primary.opacity(0.10), lineWidth: 1)
        }
    }

    private func overviewBadge(
        title: String,
        systemImage: String,
        style: ControlCenterStatusStyle
    ) -> some View {
        ControlCenterStatusBadge(title: title, systemImage: systemImage, style: style)
    }
}
