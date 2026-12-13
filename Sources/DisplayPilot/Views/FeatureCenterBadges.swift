import SwiftUI

struct FeatureEnergyBadge: View {
    let profile: DisplayPilotFeatureEnergyProfile

    var body: some View {
        Label(profile.title, systemImage: profile.systemImage)
            .featureCenterFont(.caption2, weight: .semibold)
            .foregroundStyle(.secondary)
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .background(.quaternary, in: Capsule())
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityLabel(L10n.format(
                "feature.energy.accessibility",
                "Energieprofil: %@",
                profile.title
            ))
    }
}
struct FeatureTierBadge: View {
    let requiredTier: DisplayPilotProductTier
    let currentTier: DisplayPilotProductTier
    let accessState: DisplayPilotFeatureAccessState

    var body: some View {
        Label(title, systemImage: requiredTier.systemImage)
            .featureCenterFont(.caption2, weight: .semibold)
            .foregroundStyle(accessState.isAllowed ? Color.secondary : Color.orange)
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .background((accessState.isAllowed ? Color.secondary : Color.orange).opacity(0.10), in: Capsule())
            .fixedSize(horizontal: false, vertical: true)
    }

    private var title: String {
        guard accessState.isAllowed else {
            return L10n.format("feature.tier.required", "%@ erforderlich", requiredTier.title)
        }
        if requiredTier == .pro, currentTier == .managedFull {
            return L10n.string("feature.tier.proIncluded", "Pro · enthalten")
        }
        return requiredTier.title
    }
}

struct FeatureRelationshipSummary: View {
    let descriptor: DisplayPilotFeatureDescriptor
    let settings: DisplayPilotSettings

    var body: some View {
        let unmet = DisplayPilotFeatureCatalog.unmetDependencies(for: descriptor, settings: settings)
        if !unmet.isEmpty {
            Label(
                L10n.format(
                    "feature.dependencies.missing",
                    "Benötigt: %@",
                    unmet.map(\.title).joined(separator: ", ")
                ),
                systemImage: "link.badge.plus"
            )
            .featureCenterFont(.caption)
            .foregroundStyle(.orange)
            .fixedSize(horizontal: false, vertical: true)
        } else if !descriptor.dependencies.isEmpty {
            Label(
                L10n.string("feature.dependencies.ready", "Abhängigkeiten sind aktiv"),
                systemImage: "link.circle"
            )
            .featureCenterFont(.caption)
            .foregroundStyle(.secondary)
        }
    }
}
