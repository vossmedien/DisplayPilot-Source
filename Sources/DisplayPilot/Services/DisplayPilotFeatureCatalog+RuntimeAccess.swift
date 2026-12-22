import Foundation

typealias DisplayPilotFeatureRuntimeAccessProvider = @MainActor (DisplayPilotFeatureID) -> Bool

extension DisplayPilotFeatureCatalog {
    /// Evaluates configured and dependency state as one runtime decision.
    static func hasRuntimeAccess(
        _ id: DisplayPilotFeatureID,
        settings: DisplayPilotSettings,
        extensionDescriptors: [DisplayPilotExtensionDescriptor] = BuiltInExtensionCatalog.descriptors
    ) -> Bool {
        guard let descriptor = runtimeDescriptor(
            for: id,
            extensionDescriptors: extensionDescriptors
        ) else { return false }
        return hasRuntimeAccess(descriptor, settings: settings, visited: [])
    }

    /// Authorizes changing a feature's own configured state. The target's
    /// current on/off bit is intentionally ignored, while every configured
    /// runtime dependency remains mandatory.
    static func hasConfigurationMutationAccess(
        _ id: DisplayPilotFeatureID,
        settings: DisplayPilotSettings,
        extensionDescriptors: [DisplayPilotExtensionDescriptor] = BuiltInExtensionCatalog.descriptors
    ) -> Bool {
        guard let descriptor = runtimeDescriptor(
            for: id,
            extensionDescriptors: extensionDescriptors
        ) else { return false }
        return descriptor.dependencies.allSatisfy { dependencyID in
            hasRuntimeAccess(
                dependencyID,
                settings: settings,
                extensionDescriptors: extensionDescriptors
            )
        }
    }

    static func runtimeDescriptor(
        for id: DisplayPilotFeatureID,
        extensionDescriptors: [DisplayPilotExtensionDescriptor] = BuiltInExtensionCatalog.descriptors
    ) -> DisplayPilotFeatureDescriptor? {
        if let descriptor = coreDescriptor(id: id) { return descriptor }
        return extensionDescriptors
            .first { DisplayPilotFeatureID.extensionFeature($0.id) == id }
            .map(featureDescriptor)
    }

    private static func hasRuntimeAccess(
        _ descriptor: DisplayPilotFeatureDescriptor,
        settings: DisplayPilotSettings,
        visited: Set<DisplayPilotFeatureID>
    ) -> Bool {
        guard !visited.contains(descriptor.id),
              isEnabled(descriptor, settings: settings)
        else { return false }

        var nextVisited = visited
        nextVisited.insert(descriptor.id)
        return descriptor.dependencies.allSatisfy { dependencyID in
            guard let dependency = coreDescriptor(id: dependencyID) else { return false }
            return hasRuntimeAccess(dependency, settings: settings, visited: nextVisited)
        }
    }
}
