import Foundation

actor ScreenTextCaptureHistoryService {
    private static let previousRegionKey = "previous-region"
    private let dataStore: any ExtensionDataStoring
    private let encoder = JSONEncoder()
    private let decoder = JSONDecoder()

    init(dataStore: any ExtensionDataStoring) {
        self.dataStore = dataStore
    }

    func previousRegion() async throws -> PersistedScreenCaptureRegion? {
        guard let data = try await dataStore.data(
            forKey: Self.previousRegionKey,
            extensionID: .screenTextCapture
        ) else {
            return nil
        }
        return try decoder.decode(PersistedScreenCaptureRegion.self, from: data)
    }

    func save(region: ScreenSelectionResult) async throws {
        let value = PersistedScreenCaptureRegion(selection: region)
        try await dataStore.setData(
            try encoder.encode(value),
            forKey: Self.previousRegionKey,
            extensionID: .screenTextCapture
        )
    }
}
