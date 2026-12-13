import Foundation

actor DeviceSyncManager {
    typealias EntitlementProvider = @Sendable () async -> String?

    let api: DeviceSyncRelayAPIClient?
    let configurationError: DeviceSyncError?
    let allowsDevelopmentBootstrap: Bool
    let credentials: DeviceSyncCredentialStore
    let keyStore: any ClipboardKeyStoring
    let entitlementProvider: EntitlementProvider
    nonisolated let mutationGate = DeviceSyncMutationGate()

    init(
        baseURL: URL?,
        allowsLocalHTTP: Bool,
        allowsDevelopmentAccess: Bool = false,
        keyStore: any ClipboardKeyStoring = KeychainClipboardKeyStore(),
        entitlementProvider: @escaping EntitlementProvider = { nil },
        session: URLSession? = nil,
        commercialAccessRevocationHandler: @escaping
            DeviceSyncRelayAPIClient.CommercialAccessRevocationHandler = {}
    ) {
        if let baseURL {
            do {
                api = try DeviceSyncRelayAPIClient(
                    baseURL: baseURL,
                    allowsLocalHTTP: allowsLocalHTTP,
                    session: session,
                    commercialAccessRevocationHandler: commercialAccessRevocationHandler
                )
                configurationError = nil
            } catch {
                api = nil
                configurationError = .invalidEndpoint
            }
        } else {
            api = nil
            configurationError = .relayNotConfigured
        }
        allowsDevelopmentBootstrap = allowsDevelopmentAccess && Self.isLoopbackHTTP(baseURL)
        credentials = DeviceSyncCredentialStore(keyStore: keyStore)
        self.keyStore = keyStore
        self.entitlementProvider = entitlementProvider
    }

    func localState() async throws -> DeviceSyncLocalState? {
        try await credentials.localState()
    }

    func availability() async -> DeviceSyncAvailability {
        if let configurationError { return Self.availability(for: configurationError) }
        guard let api else { return .relayNotConfigured }
        do {
            try await api.checkHealth()
            let authorization = try await bootstrapAuthorization()
            try await api.checkBootstrapAuthorization(authorization)
            return .ready
        } catch let error as DeviceSyncError {
            return Self.availability(for: error)
        } catch {
            return .relayUnavailable
        }
    }

    func createGroup(alias: String, appVersion: String) async throws -> DeviceSyncLocalState {
        let mutation = try mutationGate.capture()
        let api = try requiredAPI()
        try await api.checkHealth()
        let bootstrapAuthorization = try await bootstrapAuthorization()
        let identity = try await credentials.identity()
        try mutationGate.validate(mutation)
        let (state, bundle) = try await credentials.makeNewGroup {
            try self.mutationGate.validate(mutation)
        }
        var remoteMutationMayHaveSucceeded = false
        do {
            try mutationGate.validate(mutation)
            let request = DeviceSyncCreateGroupRequest(
                groupIdentifier: state.groupIdentifier,
                deviceIdentifier: state.deviceIdentifier,
                deviceCredentialHash: DeviceSyncRelayAPIClient.sha256(state.deviceCredential),
                recoveryCredentialHash: DeviceSyncRelayAPIClient.sha256(state.recoveryCredential),
                signingPublicKeyDER: identity.signingPublicKeyDER,
                agreementPublicKeyDER: identity.agreementPublicKeyDER,
                encryptedAlias: try DeviceSyncPairingCrypto.sealAlias(
                    normalizedAlias(alias),
                    namingKey: bundle.namingKey,
                    deviceIdentifier: state.deviceIdentifier
                ),
                appVersion: String(appVersion.prefix(40))
            )
            try mutationGate.validate(mutation)
            remoteMutationMayHaveSucceeded = true
            let response: DeviceSyncCreateGroupResponse = try await api.send(
                path: "v1/sync/groups/create",
                body: request,
                authorization: bootstrapAuthorization
            )
            guard response.groupIdentifier == state.groupIdentifier, response.keyEpoch == 1 else {
                throw DeviceSyncError.invalidServerResponse
            }
            try mutationGate.validate(mutation)
            return state
        } catch {
            try? await credentials.clearGroup(matching: state.groupIdentifier)
            if remoteMutationMayHaveSucceeded {
                await compensateRemoteMembership(
                    api: api,
                    path: "v1/sync/groups/delete",
                    state: state,
                    identity: identity
                )
            }
            throw error
        }
    }

    func joinWithRecoveryCode(
        _ recoveryCode: String,
        alias: String,
        appVersion: String
    ) async throws -> DeviceSyncLocalState {
        let mutation = try mutationGate.capture()
        let api = try requiredAPI()
        try await api.checkHealth()
        let bootstrapAuthorization = try await bootstrapAuthorization()
        let bundle = try await credentials.decodeRecoveryCode(recoveryCode)
        let identity = try await credentials.identity()
        let state = DeviceSyncLocalState(
            groupIdentifier: bundle.groupIdentifier,
            deviceIdentifier: UUID().uuidString.lowercased(),
            deviceCredential: try randomData(count: 32).base64URLEncodedString(),
            recoveryCredential: bundle.recoveryCredential,
            keyEpoch: bundle.keyEpoch,
            previousKeyEpoch: nil
        )
        let request = DeviceSyncRecoveryJoinRequest(
            groupIdentifier: state.groupIdentifier,
            recoveryCredential: state.recoveryCredential,
            deviceIdentifier: state.deviceIdentifier,
            deviceCredentialHash: DeviceSyncRelayAPIClient.sha256(state.deviceCredential),
            signingPublicKeyDER: identity.signingPublicKeyDER,
            agreementPublicKeyDER: identity.agreementPublicKeyDER,
            encryptedAlias: try DeviceSyncPairingCrypto.sealAlias(
                normalizedAlias(alias),
                namingKey: bundle.namingKey,
                deviceIdentifier: state.deviceIdentifier
            ),
            appVersion: String(appVersion.prefix(40)),
            keyEpoch: bundle.keyEpoch
        )
        var remoteMutationMayHaveSucceeded = false
        do {
            try mutationGate.validate(mutation)
            remoteMutationMayHaveSucceeded = true
            let response: DeviceSyncCreateGroupResponse = try await api.send(
                path: "v1/sync/groups/recover",
                body: request,
                authorization: bootstrapAuthorization
            )
            guard response.groupIdentifier == state.groupIdentifier,
                  response.keyEpoch == state.keyEpoch
            else { throw DeviceSyncError.invalidServerResponse }
            try mutationGate.validate(mutation)
            try await credentials.save(bundle: bundle, state: state) {
                try self.mutationGate.validate(mutation)
            }
            try mutationGate.validate(mutation)
            return state
        } catch {
            try? await credentials.clearGroup(matching: state.groupIdentifier)
            if remoteMutationMayHaveSucceeded {
                await compensateRemoteMembership(
                    api: api,
                    path: "v1/sync/groups/leave",
                    state: state,
                    identity: identity
                )
            }
            throw error
        }
    }

    func makeService(
        repository: any ClipboardRepositoryAccess,
        includesHistory: @escaping @Sendable () async -> Bool
    ) async throws -> (any ClipboardDeviceSyncing, any ClipboardSyncCryptographic) {
        guard let api, let state = try await credentials.localState() else {
            throw ClipboardSyncProviderSelectionError.deviceGroupMissing
        }
        let identity = try await credentials.identity()
        let crypto = DeviceClipboardSyncCryptoService(
            state: state,
            keyStore: keyStore,
            credentials: credentials
        )
        let transport = DisplayPilotDeviceSyncTransport(
            api: api,
            state: state,
            identity: identity,
            cursorReader: { try await repository.syncMetadata(scope: state.scope, for: "relayCursor") },
            cursorWriter: { try await repository.setSyncMetadata($0, scope: state.scope, for: "relayCursor") }
        )
        let service = ClipboardSyncService(
            repository: repository,
            crypto: crypto,
            transport: transport,
            localDeviceIdentifier: state.deviceIdentifier,
            includesHistory: includesHistory
        )
        return (service, crypto)
    }

}
