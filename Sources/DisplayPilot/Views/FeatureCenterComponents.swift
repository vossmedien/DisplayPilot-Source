import SwiftUI

struct FeatureCenterAccessBanner: View {
    let currentTier: DisplayPilotProductTier
    let enforcesTierGates: Bool

    var body: some View {
        HStack(alignment: .top, spacing: 11) {
            Image(systemName: currentTier.systemImage)
                .foregroundStyle(currentTier == .managedFull ? Color.green : Color.accentColor)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).featureCenterFont(.subheadline, weight: .semibold)
                Text(detail)
                    .featureCenterFont(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(11)
        .background(.green.opacity(currentTier == .managedFull ? 0.09 : 0.05), in: RoundedRectangle(cornerRadius: 10))
        .accessibilityIdentifier("feature-center-access-banner")
    }

    private var title: String {
        if !enforcesTierGates {
            return L10n.string("feature.access.fullDistribution.title", "Vollzugang aktiv")
        }
        if currentTier == .managedFull {
            return L10n.string("feature.access.managedFull.title", "Vollzugang aktiv – alle Pro-Funktionen enthalten")
        }
        return L10n.format("feature.access.tier.title", "Zugriffsstufe: %@", currentTier.title)
    }

    private var detail: String {
        if !enforcesTierGates {
            return L10n.string(
                "feature.access.fullDistribution.detail",
                "Alle Funktionen dieser Version sind freigeschaltet. Du kannst jedes Modul einzeln aktivieren oder deaktivieren."
            )
        }
        return L10n.string(
            "feature.access.tier.detail",
            "Deine Konfiguration bleibt bei einer Zugriffssperre erhalten und wird nach erneuter Freischaltung wieder wirksam."
        )
    }
}

struct FeatureCenterStatusSummary: View {
    let enabled: Int
    let disabled: Int
    let blocked: Int

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) { counts }
            VStack(alignment: .leading, spacing: 6) { counts }
        }
        .accessibilityIdentifier("feature-center-status-summary")
    }

    @ViewBuilder
    private var counts: some View {
        status(enabled, title: L10n.string("feature.summary.enabled", "Eingeschaltet"), color: .primary)
        status(disabled, title: L10n.string("feature.summary.disabled", "Ausgeschaltet"), color: .secondary)
        if blocked > 0 {
            status(blocked, title: L10n.string("feature.summary.blocked", "Blockiert"), color: .orange)
        }
    }

    private func status(_ value: Int, title: String, color: Color) -> some View {
        Text("\(value) \(title)")
            .featureCenterFont(.caption, weight: .semibold)
            .fixedSize(horizontal: false, vertical: true)
            .foregroundStyle(color)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(color.opacity(0.10), in: Capsule())
    }
}
