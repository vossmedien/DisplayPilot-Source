import Foundation

actor PasteMCPKeychainConnectionStore: PasteMCPConnectionStoring {
    private let secureStore: any SecureSettingsStoring
    private let encoder = JSONEncoder()
    private let decoder = JSONDecoder()

    init(secureStore: any SecureSettingsStoring = SecureSettingsStoreFactory.makeDefault()) {
        self.secureStore = secureStore
    }

    func load() async throws -> PasteMCPConnection? {
        let secureStore = secureStore
        guard let value = try await KeychainOperationExecutor.secureSettings.perform({
            try secureStore.string(for: .pasteMCPConnection)
        }),
              let data = value.data(using: .utf8)
        else { return nil }
        do {
            return try decoder.decode(PasteMCPConnection.self, from: data)
        } catch {
            throw PastePinboardMigrationError.invalidConnection
        }
    }

    func save(_ connection: PasteMCPConnection) async throws {
        let data = try encoder.encode(connection)
        guard let value = String(data: data, encoding: .utf8) else {
            throw PastePinboardMigrationError.invalidConnection
        }
        let secureStore = secureStore
        try await KeychainOperationExecutor.secureSettings.perform {
            try secureStore.setString(value, for: .pasteMCPConnection)
        }
    }

    func remove() async throws {
        let secureStore = secureStore
        try await KeychainOperationExecutor.secureSettings.perform {
            try secureStore.removeValue(for: .pasteMCPConnection)
        }
    }
}
