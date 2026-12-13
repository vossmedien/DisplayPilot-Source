import SwiftUI

extension SettingsView {
    var sectionSelection: Binding<SettingsSection?> {
        Binding(
            get: { selectedSection },
            set: { section in
                if let section { navigate(to: section) }
            }
        )
    }

    func navigate(to section: SettingsSection, featureID: DisplayPilotFeatureID? = nil) {
        let permitted = Self.permittedInitialSection(
            section, allowsApplicationRuntime: commercialStateStore.allowsApplicationRuntime
        ) ?? defaultSection
        expandedGroups.insert(SettingsNavigationPolicy.group(containing: permitted))
        selectedFeatureID = permitted == section ? featureID : nil
        selectedSection = permitted
    }

    func openFeatureSettings(_ descriptor: DisplayPilotFeatureDescriptor) {
        featureCenterPresentation.scrollTargetID = descriptor.id.rawValue
        navigate(to: descriptor.settingsSection, featureID: descriptor.id)
    }
}
