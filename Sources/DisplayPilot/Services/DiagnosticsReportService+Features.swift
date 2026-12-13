import Foundation

extension DiagnosticsReportService {
    @MainActor
    static func featureSummary(
        settings: DisplayPilotSettings,
        permissions: [PermissionItem],
        store: ExtensionPlatformStore?,
        systemHealthStore: SystemHealthStore?,
        observations: [DisplayPilotFeatureID: FeatureRuntimeObservation] = [:]
    ) -> DiagnosticsFeatureSummary {
        let descriptors = DisplayPilotFeatureCatalog.all(
            extensionDescriptors: store?.descriptors ?? BuiltInExtensionCatalog.descriptors
        )
        let items = descriptors.map { descriptor in
            let runtimeState = DisplayPilotFeatureCatalog.runtimeState(
                for: descriptor,
                settings: settings,
                extensionStates: store?.runtimeStates ?? [:],
                executingExtensionIDs: store?.executingExtensionIDs ?? [],
                permissionStates: Dictionary(uniqueKeysWithValues: permissions.map {
                    ($0.kind, $0.state)
                }),
                systemHealthActiveDemand: systemHealthStore?.activeDemand,
                observations: observations
            )
            return DiagnosticsFeatureItem(
                id: PrivacyRedactor.redactedStableIdentifier(descriptor.id.rawValue),
                enabled: DisplayPilotFeatureCatalog.isEnabled(descriptor, settings: settings),
                runtimeState: featureRuntimeStateName(runtimeState),
                energyProfile: descriptor.energyProfile.rawValue,
                activeResources: DisplayPilotFeatureCatalog.activeResources(
                    for: descriptor,
                    runtimeState: runtimeState,
                    observedResources: observations[descriptor.id]?.resources
                ).map(\.rawValue).sorted(),
                declaredResources: descriptor.resources.map(\.rawValue).sorted(),
                resourcesObserved: observations[descriptor.id]?.resources != nil,
                permissionUses: descriptor.permissions.map {
                    "\($0.kind.rawValue):\($0.scope.rawValue)"
                }.sorted(),
                counters: descriptor.activationTarget == .windowTabGroups
                    ? ["groupCount": settings.windowManagement.windowTabGroups.count,
                       "memberCount": settings.windowManagement.windowTabGroups.reduce(0) { $0 + $1.members.count }] : nil
            )
        }
        return DiagnosticsFeatureSummary(
            registeredCount: items.count,
            enabledCount: items.filter(\.enabled).count,
            backgroundActiveCount: items.filter { $0.runtimeState == "background" }.count,
            items: items
        )
    }

    static func featureRuntimeStateName(_ state: DisplayPilotFeatureRuntimeDisplayState) -> String {
        switch state {
        case .disabled: "disabled"
        case .enabled: "enabled"
        case .starting: "starting"
        case .paused: "paused"
        case .onDemand: "on-demand"
        case .background: "background"
        case .active: "active"
        case .blocked: "blocked"
        }
    }
}
