import SwiftUI

struct FeatureRuntimeBadge: View {
    let state: DisplayPilotFeatureRuntimeDisplayState

    var body: some View {
        Text(state.title)
            .featureCenterFont(.caption2, weight: .semibold)
            .foregroundStyle(color)
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .background(color.opacity(0.12), in: Capsule())
            .fixedSize(horizontal: false, vertical: true)
    }

    private var color: Color {
        switch state {
        case .disabled, .enabled, .paused: .secondary
        case .onDemand, .starting: .blue
        case .background: .green
        case .active: .mint
        case .blocked: .orange
        }
    }
}

struct FeatureRuntimeResourcesView: View {
    let descriptor: DisplayPilotFeatureDescriptor
    let runtimeState: DisplayPilotFeatureRuntimeDisplayState
    var observedResources: Set<DisplayPilotFeatureRuntimeResource>? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Label(
                L10n.string("feature.resources.declared", "Mögliche Systemzugriffe bei Verwendung"),
                systemImage: "info.circle"
            )
            .featureCenterFont(.caption, weight: .semibold)
            Text(descriptor.resources.isEmpty
                ? L10n.string("feature.resources.none", "Keine zusätzlichen Hintergrundressourcen deklariert.")
                : resourceTitles(descriptor.resources))
                .featureCenterFont(.caption2)
            if let observedResources {
                Text(observedResources.isEmpty
                    ? L10n.string("feature.resources.observedNone", "Der zuständige Dienst hält derzeit keine dieser Ressourcen.")
                    : L10n.format(
                        "feature.resources.observed", "Vom Dienst aktuell bestätigt: %@",
                        resourceTitles(observedResources)
                    ))
                    .featureCenterFont(.caption2)
            }
        }
        .foregroundStyle(.secondary)
        .fixedSize(horizontal: false, vertical: true)
    }

    private func resourceTitles(_ resources: Set<DisplayPilotFeatureRuntimeResource>) -> String {
        resources.sorted { $0.rawValue < $1.rawValue }.map(\.title).joined(separator: " · ")
    }
}

struct FeaturePermissionSummary: View {
    let descriptor: DisplayPilotFeatureDescriptor

    var body: some View {
        if descriptor.permissions.isEmpty {
            Label(
                L10n.string("feature.permission.none", "Keine zusätzliche macOS-Freigabe"),
                systemImage: "checkmark.shield"
            )
            .featureCenterFont(.caption)
            .foregroundStyle(.secondary)
        } else {
            let values = descriptor.permissions.sorted {
                if $0.scope.rawValue == $1.scope.rawValue { return $0.kind.rawValue < $1.kind.rawValue }
                return $0.scope.rawValue < $1.scope.rawValue
            }
            Text(values.map { "\($0.kind.title) (\($0.scope.title))" }.joined(separator: " · "))
                .featureCenterFont(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityLabel(values.map { "\($0.kind.title), \($0.scope.title)" }.joined(separator: ", "))
        }
    }
}
