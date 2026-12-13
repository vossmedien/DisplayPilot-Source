import Combine
import Foundation

@MainActor
final class WorkspaceProfileStore: ObservableObject {
    static let shared = WorkspaceProfileStore()

    @Published var profiles: [WorkspaceProfile]
    @Published var activeProfileID: String?
    @Published var selectedProfileID: String?
    @Published var lastMessage: String?
    @Published var lastError: String?

    var onProfileApplied: ((String) -> Void)?

    let settingsStore: DisplayPilotSettingsStore
    let fileService: WorkspaceProfileFileService
    let localDevice: LocalDeviceIdentity

    init(
        settingsStore: DisplayPilotSettingsStore = .shared,
        fileService: WorkspaceProfileFileService = WorkspaceProfileFileService(),
        localDevice: LocalDeviceIdentity = .current
    ) {
        self.settingsStore = settingsStore
        self.fileService = fileService
        self.localDevice = localDevice

        let loadedProfiles = settingsStore.settings.workspaceProfiles.isEmpty
            ? WorkspaceProfile.defaultProfiles(
                localDeviceName: localDevice.name,
                inputProfiles: settingsStore.settings.input.routingProfiles
            )
            : settingsStore.settings.workspaceProfiles
        self.profiles = loadedProfiles
        self.activeProfileID = settingsStore.settings.activeWorkspaceProfileID
        self.selectedProfileID = settingsStore.settings.activeWorkspaceProfileID ?? loadedProfiles.first?.id
        persist()
    }

    var selectedProfile: WorkspaceProfile? {
        guard let selectedProfileID else {
            return profiles.first
        }

        return profile(withID: selectedProfileID) ?? profiles.first
    }

    func profile(withID id: String) -> WorkspaceProfile? {
        profiles.first { $0.id == id }
    }

    func clearStatus() {
        lastMessage = nil
        lastError = nil
    }

    func reloadFromSettings() {
        let loadedProfiles = settingsStore.settings.workspaceProfiles.isEmpty
            ? WorkspaceProfile.defaultProfiles(
                localDeviceName: localDevice.name,
                inputProfiles: settingsStore.settings.input.routingProfiles
            )
            : settingsStore.settings.workspaceProfiles

        profiles = loadedProfiles
        activeProfileID = settingsStore.settings.activeWorkspaceProfileID
        selectedProfileID = settingsStore.settings.activeWorkspaceProfileID ?? loadedProfiles.first?.id
        clearStatus()
    }

    static func displayKey(for display: DimmableDisplay) -> String {
        display.persistentID ?? "display-\(display.id)"
    }

    func persist() {
        settingsStore.setWorkspaceProfiles(profiles, activeProfileID: activeProfileID)
    }
}
