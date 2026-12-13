import Foundation

extension CommercialV2APIProviding {
    func claimManagedFullAccess(
        installationID: String,
        deviceLabel: String
    ) async throws -> CommercialV2SignedProductReceipt {
        throw CommercialV2APIError.unavailable
    }
}

extension CommercialV2APIClient {
    func claimManagedFullAccess(
        installationID: String,
        deviceLabel: String
    ) async throws -> CommercialV2SignedProductReceipt {
        struct Body: Encodable { let installationID: String; let deviceLabel: String }
        return try await send(
            path: "v2/access/managed-full",
            body: Body(installationID: installationID, deviceLabel: deviceLabel),
            as: CommercialV2ManagedFullAccessResponse.self
        ).receipt
    }
}
