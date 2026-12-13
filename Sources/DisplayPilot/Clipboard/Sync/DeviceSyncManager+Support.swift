import Foundation
import Security

extension DeviceSyncManager {
    func recoveryCode() async throws -> String { try await credentials.recoveryCode() }

    func isActivationConfirmed(assumeLegacyActive: Bool) async throws -> Bool {
        let mutation = try mutationGate.capture()
        let result = try await credentials.isActivationConfirmed(
            assumeLegacyActive: assumeLegacyActive
        ) {
            try self.mutationGate.validate(mutation)
        }
        try mutationGate.validate(mutation)
        return result
    }

    func confirmActivation() async throws {
        let mutation = try mutationGate.capture()
        guard let state = try await credentials.localState() else {
            throw DeviceSyncError.notConfigured
        }
        try mutationGate.validate(mutation)
        try await credentials.confirmActivation {
            try self.mutationGate.validate(mutation)
        }
        do {
            try mutationGate.validate(mutation)
        } catch {
            try? await credentials.markActivationPending(matching: state.groupIdentifier)
            throw error
        }
    }

    func clearLocalGroup() async throws { try await credentials.clearGroup() }

    nonisolated func invalidatePendingSensitiveOperations() {
        mutationGate.invalidate()
    }

    func compensateRemoteMembership(
        api: DeviceSyncRelayAPIClient,
        path: String,
        state: DeviceSyncLocalState,
        identity: DeviceSyncIdentity?
    ) async {
        guard let identity else { return }
        await Task.detached {
            let _: DeviceSyncEmptyResponse? = try? await api.send(
                path: path,
                body: DeviceSyncEmptyResponse(ok: true),
                authorization: .device(
                    state: state,
                    signingPrivateKey: identity.signingPrivateKey
                )
            )
        }.value
    }

    func compensateApprovedPairing(deviceIdentifier: String) async {
        await Task.detached(priority: .utility) { [self] in
            _ = try? await revokeDevice(deviceIdentifier)
        }.value
    }

    func authorization() async throws -> DeviceSyncRelayAPIClient.Authorization {
        guard let state = try await credentials.localState() else { throw DeviceSyncError.notConfigured }
        return .device(state: state, signingPrivateKey: try await credentials.identity().signingPrivateKey)
    }

    func requiredAPI() throws -> DeviceSyncRelayAPIClient {
        if let configurationError { throw configurationError }
        guard let api else { throw DeviceSyncError.relayNotConfigured }
        return api
    }

    func bootstrapAuthorization() async throws -> DeviceSyncRelayAPIClient.Authorization {
        if let entitlement = await entitlementProvider()?.trimmingCharacters(in: .whitespacesAndNewlines),
           !entitlement.isEmpty {
            return .bootstrap(entitlement: entitlement)
        }
        if allowsDevelopmentBootstrap { return .localDevelopment }
        throw DeviceSyncError.trialOrLicenseRequired
    }

    func normalizedAlias(_ value: String) -> String {
        let result = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return result.isEmpty ? "Mac" : String(result.prefix(80))
    }

    func randomData(count: Int) throws -> Data {
        var value = Data(count: count)
        let status = value.withUnsafeMutableBytes { buffer in
            SecRandomCopyBytes(kSecRandomDefault, buffer.count, buffer.baseAddress!)
        }
        guard status == errSecSuccess else { throw ClipboardKeyStoreError.randomGeneration(status) }
        return value
    }

    static func isLoopbackHTTP(_ url: URL?) -> Bool {
        guard let url, url.scheme?.lowercased() == "http" else { return false }
        return ["localhost", "127.0.0.1"].contains(url.host?.lowercased() ?? "")
    }

    static func availability(for error: DeviceSyncError) -> DeviceSyncAvailability {
        switch error {
        case .relayNotConfigured: .relayNotConfigured
        case .invalidEndpoint: .invalidEndpoint
        case .trialOrLicenseRequired: .trialOrLicenseRequired
        case .licenseExpiredOrRevoked: .licenseExpiredOrRevoked
        case .serverMaintenance: .serverMaintenance
        case .incompatibleResponse, .invalidServerResponse: .incompatibleResponse
        default: .relayUnavailable
        }
    }
}
