import Combine
import Foundation

@MainActor
final class DisplayNameStore: ObservableObject {
    static let shared = DisplayNameStore()

    @Published private var customNamesByPersistentID: [String: String] = [:]

    private let settingsStore: DisplayPilotSettingsStore

    init(settingsStore: DisplayPilotSettingsStore = .shared) {
        self.settingsStore = settingsStore
        self.customNamesByPersistentID = settingsStore.settings.displayNamesByPersistentID
    }

    func displayName(for identity: DisplayIdentity) -> String {
        let customName = customNamesByPersistentID[identity.id]?.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let customName, !customName.isEmpty else {
            return identity.name
        }

        return customName
    }

    func displayName(for display: DimmableDisplay) -> String {
        let customName = customNamesByPersistentID[displayKey(for: display)]?.trimmingCharacters(in: .whitespacesAndNewlines)
        if let customName, !customName.isEmpty {
            return customName
        }

        if let identity = DisplayIdentity.knownIdentity(for: display) {
            return identity.name
        }

        return display.name
    }

    func customName(for identity: DisplayIdentity) -> String {
        customNamesByPersistentID[identity.id] ?? ""
    }

    func customName(for display: DimmableDisplay) -> String {
        customNamesByPersistentID[displayKey(for: display)] ?? ""
    }

    func setCustomName(_ name: String, for identity: DisplayIdentity) {
        setCustomName(name, forDisplayKey: identity.id)
    }

    func setCustomName(_ name: String, for display: DimmableDisplay) {
        setCustomName(name, forDisplayKey: displayKey(for: display))
    }

    func resetCustomNames(for displays: [DimmableDisplay]) {
        let displayKeys = displays.map(displayKey(for:))
        for displayKey in displayKeys {
            customNamesByPersistentID.removeValue(forKey: displayKey)
        }
        settingsStore.resetDisplayNames(for: displayKeys)
    }

    func resetCustomNames() {
        let displayKeys = Set(customNamesByPersistentID.keys).union(DisplayIdentity.known.map(\.id))
        for displayKey in displayKeys {
            customNamesByPersistentID.removeValue(forKey: displayKey)
        }
        settingsStore.resetDisplayNames(for: Array(displayKeys))
    }

    func reloadFromSettings() {
        customNamesByPersistentID = settingsStore.settings.displayNamesByPersistentID
    }

    private func setCustomName(_ name: String, forDisplayKey displayKey: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)

        if trimmed.isEmpty {
            customNamesByPersistentID.removeValue(forKey: displayKey)
        } else {
            customNamesByPersistentID[displayKey] = trimmed
        }
        settingsStore.setDisplayName(trimmed, forPersistentID: displayKey)
    }

    private func displayKey(for display: DimmableDisplay) -> String {
        DisplayConnection.key(for: display)
    }
}
