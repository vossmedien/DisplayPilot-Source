import Foundation

struct FeatureSetupDraft: Equatable {
    static let descriptors = DisplayPilotFeatureCatalog.all(extensionDescriptors: BuiltInExtensionCatalog.descriptors)
    static let recommendedIDs: Set<DisplayPilotFeatureID> = [.displayControl, .commandPalette, .privacyGuard]
    static let separateSetupIDs: Set<DisplayPilotFeatureID> = [.clipboardSync, .clipboardCustomScripts, .clipboardMCP]

    var page: FeatureSetupPage
    var selectedIDs: Set<DisplayPilotFeatureID>
    var clipboardConsent: Bool
    var acceptedExtensionVersions: [String: Int]
    let initialIDs: Set<DisplayPilotFeatureID>
    let automaticallyPresents: Bool

    init(settings: DisplayPilotSettings) {
        initialIDs = Set(Self.descriptors.filter {
            DisplayPilotFeatureCatalog.isConfiguredEnabled($0, settings: settings) &&
                DisplayPilotFeatureCatalog.hasActiveRuntimeConfiguration($0, settings: settings)
        }.map(\.id))
        let progress = settings.featureSetup.flatMap { $0.isCompleted ? nil : $0 }
        page = progress?.page ?? .welcome
        selectedIDs = (progress?.selectedIDs ?? initialIDs).intersection(Set(Self.descriptors.map(\.id)))
        clipboardConsent = settings.clipboard.hasAcceptedPrivacyDisclosure || progress?.clipboardConsent == true
        acceptedExtensionVersions = progress?.acceptedExtensionVersions ?? [:]
        automaticallyPresents = progress?.automaticallyPresents ?? false
        for extensionDescriptor in BuiltInExtensionCatalog.descriptors {
            let state = settings.extensions.state(for: extensionDescriptor.id)
            if state.acceptedCapabilityDisclosureVersion == extensionDescriptor.schemaVersion {
                acceptedExtensionVersions[extensionDescriptor.id.rawValue] = extensionDescriptor.schemaVersion
            }
        }
        if settings.privacyGuard.isEnabled { selectedIDs.insert(.privacyGuard) }
    }

    var progress: FeatureSetupProgress {
        FeatureSetupProgress(
            automaticallyPresents: automaticallyPresents, page: page, selectedIDs: selectedIDs,
            clipboardConsent: clipboardConsent, acceptedExtensionVersions: acceptedExtensionVersions
        )
    }

    var selectedDescriptors: [DisplayPilotFeatureDescriptor] {
        Self.descriptors.filter { selectedIDs.contains($0.id) && !Self.separateSetupIDs.contains($0.id) }
    }

    var requiredPermissions: [PermissionKind] {
        PermissionKind.allCases.filter { kind in
            selectedDescriptors.contains { descriptor in
                descriptor.permissions.contains { $0.kind == kind && $0.scope == .required }
            }
        }
    }

    var consentIsComplete: Bool {
        (!selectedIDs.contains(.clipboardHistory) || clipboardConsent) &&
        selectedDescriptors.allSatisfy { descriptor in
            guard case .builtInExtension(let id) = descriptor.activationTarget,
                  let extensionDescriptor = BuiltInExtensionCatalog.descriptor(id: id)
            else { return true }
            return acceptedExtensionVersions[id.rawValue] == extensionDescriptor.schemaVersion
        }
    }

    mutating func select(_ enabled: Bool, descriptor: DisplayPilotFeatureDescriptor) {
        guard !Self.separateSetupIDs.contains(descriptor.id), descriptor.id != .privacyGuard else { return }
        if enabled {
            addWithDependencies(descriptor.id)
        } else {
            selectedIDs.remove(descriptor.id)
            var removed = true
            while removed {
                removed = false
                for feature in Self.descriptors where selectedIDs.contains(feature.id) &&
                    !Self.separateSetupIDs.contains(feature.id) {
                    if !feature.dependencies.isSubset(of: selectedIDs) {
                        selectedIDs.remove(feature.id)
                        removed = true
                    }
                }
            }
        }
    }

    mutating func useRecommendedSelection() {
        selectedIDs = Self.recommendedIDs.union(initialIDs.intersection(Self.separateSetupIDs))
    }

    private mutating func addWithDependencies(_ id: DisplayPilotFeatureID) {
        guard selectedIDs.insert(id).inserted,
              let descriptor = Self.descriptors.first(where: { $0.id == id })
        else { return }
        for dependency in descriptor.dependencies { addWithDependencies(dependency) }
    }
}
