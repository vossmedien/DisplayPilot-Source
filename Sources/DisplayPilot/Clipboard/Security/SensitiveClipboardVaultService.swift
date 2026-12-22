import CryptoKit
import Foundation

actor SensitiveClipboardVaultService: SensitiveClipboardVaultStoring {
    struct LegacyEnvelope: Codable {
        let version: Int
        let combinedCiphertext: Data
    }

    static let shared = SensitiveClipboardVaultService()
    static let maximumRecords = 500
    static let maximumFileBytes = 16 * 1_024 * 1_024
    let keyProvider: any SensitiveClipboardVaultKeyProviding
    let sealingKeyProvider: any SensitiveClipboardVaultSealingKeyProviding
    private let authenticatesEmptyLegacyVault: Bool
    let vaultURLOverride: URL?
    let sealedVaultURLOverride: URL?
    let fileOperations: SensitiveClipboardVaultFileOperations
    let encoder = PropertyListEncoder()
    let decoder = PropertyListDecoder()
    var automaticRecordIDsByDigest: [Data: String] = [:]
    var authenticatedRecordsByID: [String: AuthenticatedRecord] = [:]
    var hasAuthenticatedSnapshot = false
    var cacheGeneration: UInt64 = 0
    var cacheResetDepth = 0

    init(
        keyProvider: any SensitiveClipboardVaultKeyProviding = UserPresenceSensitiveClipboardVaultKeyProvider(),
        sealingKeyProvider: (any SensitiveClipboardVaultSealingKeyProviding)? = nil,
        vaultURL: URL? = nil,
        sealedVaultURL: URL? = nil,
        fileOperations: SensitiveClipboardVaultFileOperations = SensitiveClipboardVaultFileOperations()
    ) {
        self.keyProvider = keyProvider
        if let sealingKeyProvider {
            self.sealingKeyProvider = sealingKeyProvider
            self.authenticatesEmptyLegacyVault = false
        } else if let combined = keyProvider as? any SensitiveClipboardVaultSealingKeyProviding {
            self.sealingKeyProvider = combined
            self.authenticatesEmptyLegacyVault = false
        } else {
            self.sealingKeyProvider = UserPresenceSensitiveClipboardVaultKeyProvider()
            self.authenticatesEmptyLegacyVault = true
        }
        self.vaultURLOverride = vaultURL
        self.sealedVaultURLOverride = sealedVaultURL
        self.fileOperations = fileOperations
        encoder.outputFormat = .binary
    }

    func hasStoredRecords() async -> Bool {
        do {
            let sealedHasRecords = try sealedFile().records.isEmpty == false
            let legacyMayHaveRecords = try hasStoredData(at: vaultURL())
            return sealedHasRecords || legacyMayHaveRecords
        } catch {
            // A damaged/non-readable vault stays discoverable so recovery remains possible.
            return true
        }
    }

    func records(reason: String) async throws -> [SensitiveClipboardVaultRecord] {
        let capturedCacheGeneration = cacheGeneration
        let mayPopulateCache = cacheResetDepth == 0
        var completed = false
        defer {
            if !completed, isCacheGenerationCurrent(capturedCacheGeneration) {
                invalidateAuthenticatedSnapshot()
            }
        }
        var openingPrivateKey: Data?
        var legacyKey: SymmetricKey?
        var sealingPublicKey: Data?
        var authenticatedEmptyVault = false
        while true {
            try Task.checkCancellation()
            guard isCacheGenerationCurrent(capturedCacheGeneration) else { throw CancellationError() }
            let hasSealed = try hasStoredData(at: sealedVaultURL())
            let hasLegacy = try hasStoredData(at: vaultURL())
            if hasSealed, openingPrivateKey == nil {
                openingPrivateKey = try await sealingKeyProvider
                    .authenticatedOpeningPrivateKey(reason: reason)
                continue
            }
            if hasLegacy, legacyKey == nil {
                legacyKey = try await keyProvider.authenticatedKey(reason: reason)
                continue
            }
            if hasLegacy || hasSealed, sealingPublicKey == nil {
                sealingPublicKey = try await sealingKeyProvider.sealingPublicKeyDER()
                continue
            }
            if !hasSealed, !hasLegacy, !authenticatedEmptyVault {
                if authenticatesEmptyLegacyVault {
                    legacyKey = try await keyProvider.authenticatedKey(reason: reason)
                } else {
                    _ = try await sealingKeyProvider.sealingPublicKeyDER()
                    try Task.checkCancellation()
                    guard isCacheGenerationCurrent(capturedCacheGeneration) else { throw CancellationError() }
                    openingPrivateKey = try await sealingKeyProvider
                        .authenticatedOpeningPrivateKey(reason: reason)
                }
                authenticatedEmptyVault = true
                continue
            }
            let result = try finishReadingRecords(
                hasSealed: hasSealed,
                hasLegacy: hasLegacy,
                openingPrivateKey: openingPrivateKey,
                legacyKey: legacyKey,
                sealingPublicKey: sealingPublicKey,
                populatesCache: mayPopulateCache
            )
            completed = true
            return result
        }
    }

    func deleteRecords(ids: Set<String>, reason: String) async throws {
        guard !ids.isEmpty else { return }
        let generation = cacheGeneration
        var completed = false
        defer {
            if !completed, isCacheGenerationCurrent(generation) { invalidateAuthenticatedSnapshot() }
        }
        var privateKey: Data?
        var legacyKey: SymmetricKey?
        var authenticatedEmptyVault = false
        while true {
            try Task.checkCancellation()
            guard isCacheGenerationCurrent(generation) else { throw CancellationError() }
            let hasSealed = try hasStoredData(at: sealedVaultURL())
            let hasLegacy = try hasStoredData(at: vaultURL())
            // Multi-delete is atomic only in the canonical sealed file. The
            // existing explicit unlock must finish legacy consolidation first.
            guard ids.count == 1 || !hasLegacy else { throw SensitiveClipboardVaultError.invalidData }
            if hasSealed, privateKey == nil {
                privateKey = try await sealingKeyProvider.authenticatedOpeningPrivateKey(reason: reason)
                continue
            }
            if hasLegacy, legacyKey == nil {
                legacyKey = try await keyProvider.authenticatedKey(reason: reason)
                continue
            }
            if !hasSealed, !hasLegacy, !authenticatedEmptyVault {
                try await authenticateEmptyVault(reason: reason)
                authenticatedEmptyVault = true
                continue
            }
            // Re-read after authentication and validate both existing formats
            // before writing. Shelf unlock already canonicalizes legacy data;
            // its selected batch is one atomic sealed-file write, not N deletes.
            var file = try sealedFile()
            if hasSealed, let privateKey {
                _ = try file.records.map {
                    try SensitiveClipboardVaultSealedCrypto.open($0, privateKeyData: privateKey)
                }
            }
            var legacy = try legacyKey.map { try openLegacy(using: $0) }
            file.records.removeAll { ids.contains($0.id) }
            // The user's deletion outranks an earlier eviction of the same record.
            file.evictedIDs?.removeAll { ids.contains($0) }
            legacy?.removeAll { ids.contains($0.id) }
            try Task.checkCancellation()
            guard isCacheGenerationCurrent(generation) else { throw CancellationError() }
            if hasSealed { try writeSealed(file) }
            if let legacy, let legacyKey { try writeLegacy(legacy, using: legacyKey) }
            for id in ids { forgetCachedRecord(id: id) }
            completed = true
            return
        }
    }

    func lock() async {
        cacheGeneration &+= 1
        cacheResetDepth += 1
        automaticRecordIDsByDigest.removeAll()
        invalidateAuthenticatedSnapshot()
        NotificationCenter.default.post(name: .displayPilotProtectedVaultDidLock, object: nil)
        if let clearing = keyProvider as? any SensitiveClipboardVaultAuthenticationClearing {
            await clearing.clearAuthenticationSession()
        }
        if let clearing = sealingKeyProvider as? any SensitiveClipboardVaultAuthenticationClearing {
            await clearing.clearAuthenticationSession()
        }
        // `lock()` is intentionally reentrant so automatic public-key capture can
        // continue. Clear again after the awaits to remove digests added in that race.
        automaticRecordIDsByDigest.removeAll()
        invalidateAuthenticatedSnapshot()
        cacheResetDepth = max(0, cacheResetDepth - 1)
    }

    func authenticateEmptyVault(reason: String) async throws {
        let generation = cacheGeneration
        try Task.checkCancellation()
        guard isCacheGenerationCurrent(generation) else { throw CancellationError() }
        if authenticatesEmptyLegacyVault {
            _ = try await keyProvider.authenticatedKey(reason: reason)
        } else {
            _ = try await sealingKeyProvider.sealingPublicKeyDER()
            try Task.checkCancellation()
            guard isCacheGenerationCurrent(generation) else { throw CancellationError() }
            _ = try await sealingKeyProvider.authenticatedOpeningPrivateKey(reason: reason)
        }
        try Task.checkCancellation()
        guard isCacheGenerationCurrent(generation) else { throw CancellationError() }
    }

    func contentDigest(_ text: String) -> Data { Data(SHA256.hash(data: Data(text.utf8))) }

    func isCacheGenerationCurrent(_ generation: UInt64) -> Bool {
        cacheResetDepth == 0 && cacheGeneration == generation
    }

    func forgetCachedRecord(id: String) {
        automaticRecordIDsByDigest = automaticRecordIDsByDigest.filter { $0.value != id }
        authenticatedRecordsByID.removeValue(forKey: id)
    }
}
