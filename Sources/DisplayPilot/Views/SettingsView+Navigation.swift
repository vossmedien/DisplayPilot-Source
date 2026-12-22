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
        expandedGroups.insert(SettingsNavigationPolicy.group(containing: section))
        selectedFeatureID = featureID
        selectedSection = section
    }

    func openFeatureSettings(_ descriptor: DisplayPilotFeatureDescriptor) {
        featureCenterPresentation.scrollTargetID = descriptor.id.rawValue
        navigate(to: descriptor.settingsSection, featureID: descriptor.id)
    }
}
