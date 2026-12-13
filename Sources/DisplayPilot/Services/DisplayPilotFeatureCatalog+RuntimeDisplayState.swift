import Foundation

extension DisplayPilotFeatureCatalog {
    static func runtimeState(
        for descriptor: DisplayPilotFeatureDescriptor,
        settings: DisplayPilotSettings,
        extensionStates: [DisplayPilotExtensionID: DisplayPilotExtensionRuntimeState],
        executingExtensionIDs: Set<DisplayPilotExtensionID>,
        permissionStates: [PermissionKind: PermissionGrantState]? = nil,
        isPrivacyGuardActive: Bool? = nil,
        isAdaptiveDisplayApplying: Bool? = nil,
        systemHealthActiveDemand: SystemHealthDemand? = nil,
        observations: [DisplayPilotFeatureID: FeatureRuntimeObservation] = [:]
    ) -> DisplayPilotFeatureRuntimeDisplayState {
        guard isConfiguredEnabled(descriptor, settings: settings) else { return .disabled }
        if descriptor.activationTarget == .clipboard,
           !settings.clipboard.canAccessHistory {
            return .blocked
        }
        guard unmetDependencies(for: descriptor, settings: settings).isEmpty else { return .blocked }
        guard meetsOperationalRequirement(descriptor, settings: settings),
              hasActiveRuntimeConfiguration(descriptor, settings: settings)
        else { return .onDemand }
        if let permissionStates,
           descriptor.permissions.contains(where: {
               $0.scope == .required && permissionStates[$0.kind] != .granted
           }) {
            return .blocked
        }
        if case .builtInExtension(let extensionID) = descriptor.activationTarget {
            switch extensionStates[extensionID] ?? .inactive {
            case .permissionMissing, .failed: return .blocked
            case .starting: return .starting
            case .inactive: return .enabled
            case .active: break
            }
            if executingExtensionIDs.contains(extensionID) { return .active }
            if let observation = observations[descriptor.id] { return observation.state }
            // Finder's start contract includes successful event-tap registration.
            // Other extensions only prepare an on-demand workspace at start.
            return extensionID == .finderCutPaste ? .background : .onDemand
        }
        if let observation = observations[descriptor.id] { return observation.state }
        if descriptor.activationTarget == .privacyGuard, let isPrivacyGuardActive {
            return isPrivacyGuardActive ? .active : .onDemand
        }
        if descriptor.activationTarget == .adaptiveDisplay, let isAdaptiveDisplayApplying {
            if isAdaptiveDisplayApplying { return .active }
            return settings.adaptiveDisplay.isPaused ? .paused : .enabled
        }
        if descriptor.id == .systemHealth, let systemHealthActiveDemand {
            return systemHealthActiveDemand.isEmpty ? .onDemand : .enabled
        }
        return .enabled
    }
}
