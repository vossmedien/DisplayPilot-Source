import SwiftUI

struct FeatureAvailabilityNotice: View {
    let descriptor: DisplayPilotFeatureDescriptor
    let runtime: DisplayPilotFeatureRuntimeDisplayState
    let settings: DisplayPilotSettings
    let permissions: [PermissionKind: PermissionGrantState]
    var issue: String?
    let allowsMutations: Bool

    var body: some View {
        if let message {
            Label(message, systemImage: "exclamationmark.circle")
                .featureCenterFont(.caption)
                .foregroundStyle(.orange)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("feature-issue-\(descriptor.id.rawValue)")
        }
    }

    private var message: String? {
        guard DisplayPilotFeatureCatalog.isConfiguredEnabled(descriptor, settings: settings) else { return nil }
        if let issue, !issue.isEmpty { return issue }
        guard runtime == .blocked else {
            if DisplayPilotFeatureCatalog.isConfiguredEnabled(descriptor, settings: settings),
               !DisplayPilotFeatureCatalog.meetsOperationalRequirement(descriptor, settings: settings) {
                return L10n.string("feature.configuration.required", "Wähle in den Einstellungen die gewünschte Einrichtung.")
            }
            return nil
        }
        if !allowsMutations {
            return L10n.string("commercial.error.accessRequired", "Für diese Aktion ist ein aktiver Trial oder eine Lizenz erforderlich.")
        }
        let missing = DisplayPilotFeatureCatalog.unmetDependencies(for: descriptor, settings: settings)
        if !missing.isEmpty {
            return L10n.format("feature.dependencies.missing", "Benötigt: %@", missing.map(\.title).joined(separator: ", "))
        }
        let missingPermissions = descriptor.permissions.filter {
            $0.scope == .required && permissions[$0.kind] != .granted
        }.sorted { $0.kind.rawValue < $1.kind.rawValue }
        if !missingPermissions.isEmpty {
            return L10n.format(
                "feature.permission.setupRequired",
                "Gib diese Funktion in den Berechtigungen frei: %@.",
                missingPermissions.map { $0.kind.title }.joined(separator: ", ")
            )
        }
        return L10n.string("feature.configuration.blocked", "Die Funktion ist noch nicht bereit. Öffne ihre Einstellungen, um die Ursache zu prüfen.")
    }
}
