import Foundation

struct InstallationIdentityStore: Sendable {
    let secureStore: any SecureSettingsStoring

    func loadOrCreate() throws -> String {
        if let existing = try secureStore.string(for: .commercialInstallationID), !existing.isEmpty {
            return existing
        }
        let identifier = UUID().uuidString.lowercased()
        try secureStore.setString(identifier, for: .commercialInstallationID)
        return identifier
    }
}
