import Foundation

typealias DisplayPilotFeatureRuntimeAccessProvider = @MainActor (DisplayPilotFeatureID) -> Bool

extension DisplayPilotFeatureCatalog {
    /// Evaluates configured state, dependency state and commercial access as
    /// one runtime decision. Callers retain the persisted configuration when
    /// access is denied; only listeners and operations are suppressed.
    @MainActor
    static func hasRuntimeAccess(
        _ id: DisplayPilotFeatureID,
        settings: DisplayPilotSettings,
        extensionDescriptors: [DisplayPilotExtensionDescriptor] = BuiltInExtensionCatalog.descriptors,
        featureAccessProvider: @MainActor (DisplayPilotFeatureDescriptor) -> Bool
    ) -> Bool {
        guard let descriptor = runtimeDescriptor(
            for: id,
            extensionDescriptors: extensionDescriptors
        ) else { return false }
        return hasRuntimeAccess(
            descriptor,
            settings: settings,
            visited: [],
            featureAccessProvider: featureAccessProvider
        )
    }

    /// Evaluates product policy without consulting the user's configured
    /// on/off state. This is reserved for restoring an already-authorized
    /// Workspace transaction and still includes every commercial dependency.
    @MainActor
    static func hasProductAccess(
        _ id: DisplayPilotFeatureID,
        extensionDescriptors: [DisplayPilotExtensionDescriptor] = BuiltInExtensionCatalog.descriptors,
        featureAccessProvider: @MainActor (DisplayPilotFeatureDescriptor) -> Bool
    ) -> Bool {
        guard let descriptor = runtimeDescriptor(
            for: id,
            extensionDescriptors: extensionDescriptors
        ) else { return false }
        return hasProductAccess(
            descriptor,
            visited: [],
            featureAccessProvider: featureAccessProvider
        )
    }

    /// Authorizes changing a feature's own configured state. The target's
    /// current on/off bit is intentionally ignored, while product access and
    /// every configured runtime dependency remain mandatory.
    @MainActor
    static func hasConfigurationMutationAccess(
        _ id: DisplayPilotFeatureID,
        settings: DisplayPilotSettings,
        extensionDescriptors: [DisplayPilotExtensionDescriptor] = BuiltInExtensionCatalog.descriptors,
        featureAccessProvider: @MainActor (DisplayPilotFeatureDescriptor) -> Bool
    ) -> Bool {
        guard let descriptor = runtimeDescriptor(
            for: id,
            extensionDescriptors: extensionDescriptors
        ), hasProductAccess(
            descriptor,
            visited: [],
            featureAccessProvider: featureAccessProvider
        ) else { return false }
        return descriptor.dependencies.allSatisfy { dependencyID in
            hasRuntimeAccess(
                dependencyID,
                settings: settings,
                extensionDescriptors: extensionDescriptors,
                featureAccessProvider: featureAccessProvider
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

    @MainActor
    private static func hasRuntimeAccess(
        _ descriptor: DisplayPilotFeatureDescriptor,
        settings: DisplayPilotSettings,
        visited: Set<DisplayPilotFeatureID>,
        featureAccessProvider: @MainActor (DisplayPilotFeatureDescriptor) -> Bool
    ) -> Bool {
        guard !visited.contains(descriptor.id),
              featureAccessProvider(descriptor),
              isEnabled(descriptor, settings: settings)
        else { return false }

        var nextVisited = visited
        nextVisited.insert(descriptor.id)
        return descriptor.dependencies.allSatisfy { dependencyID in
            guard let dependency = coreDescriptor(id: dependencyID) else { return false }
            return hasRuntimeAccess(
                dependency,
                settings: settings,
                visited: nextVisited,
                featureAccessProvider: featureAccessProvider
            )
        }
    }


    @MainActor
    private static func hasProductAccess(
        _ descriptor: DisplayPilotFeatureDescriptor,
        visited: Set<DisplayPilotFeatureID>,
        featureAccessProvider: @MainActor (DisplayPilotFeatureDescriptor) -> Bool
    ) -> Bool {
        guard !visited.contains(descriptor.id),
              featureAccessProvider(descriptor)
        else { return false }

        var nextVisited = visited
        nextVisited.insert(descriptor.id)
        return descriptor.dependencies.allSatisfy { dependencyID in
            guard let dependency = coreDescriptor(id: dependencyID) else { return false }
            return hasProductAccess(
                dependency,
                visited: nextVisited,
                featureAccessProvider: featureAccessProvider
            )
        }
    }
}
