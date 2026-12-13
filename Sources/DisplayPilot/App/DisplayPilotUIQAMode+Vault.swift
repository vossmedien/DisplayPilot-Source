import CryptoKit
import Foundation

actor DisplayPilotUIQAVaultKeyProvider:
    SensitiveClipboardVaultKeyProviding,
    SensitiveClipboardVaultSealingKeyProviding
{
    private let rootBinding: Data
    private var openingPrivateKey: Data?

    init(rootDirectory: URL) {
        rootBinding = Data(rootDirectory.standardizedFileURL.path.utf8)
    }

    func authenticatedKey(reason _: String) async throws -> SymmetricKey {
        SymmetricKey(data: digest(label: "legacy-symmetric-key"))
    }

    func sealingPublicKeyDER() async throws -> Data {
        try privateKey().publicKey.derRepresentation
    }

    func authenticatedOpeningPrivateKey(reason _: String) async throws -> Data {
        try privateKey().rawRepresentation
    }

    private func privateKey() throws -> P256.KeyAgreement.PrivateKey {
        if let openingPrivateKey {
            return try P256.KeyAgreement.PrivateKey(rawRepresentation: openingPrivateKey)
        }
        for counter in UInt32(0)..<UInt32.max {
            var counter = counter.bigEndian
            var input = Data("DisplayPilot.UIQA.Vault.opening-key\0".utf8)
            input.append(rootBinding)
            withUnsafeBytes(of: &counter) { input.append(contentsOf: $0) }
            if let key = try? P256.KeyAgreement.PrivateKey(
                rawRepresentation: Data(SHA256.hash(data: input))
            ) {
                openingPrivateKey = key.rawRepresentation
                return key
            }
        }
        throw SensitiveClipboardVaultError.invalidKey
    }

    private func digest(label: String) -> Data {
        var input = Data("DisplayPilot.UIQA.Vault.\(label)\0".utf8)
        input.append(rootBinding)
        return Data(SHA256.hash(data: input))
    }
}

@MainActor
extension DisplayPilotUIQAMode {
    static let vaultSeedVersion = "sensitive-vault-v1"
    static let vaultFixtureTitle = "QA-Tresor-Eintrag"
    static let vaultFixtureSource = "de.vossmedien.DisplayPilot.uiqa"

    func makeSensitiveVault() -> SensitiveClipboardVaultService {
        let vaultRoot = rootDirectory.appendingPathComponent("Vault", isDirectory: true)
        let keyProvider = DisplayPilotUIQAVaultKeyProvider(rootDirectory: rootDirectory)
        return SensitiveClipboardVaultService(
            keyProvider: keyProvider,
            sealingKeyProvider: keyProvider,
            vaultURL: vaultRoot.appendingPathComponent("vault.bin"),
            sealedVaultURL: vaultRoot.appendingPathComponent("vault-v2.bin")
        )
    }

    func seedSensitiveVaultIfNeeded(
        vault: (any SensitiveClipboardVaultStoring)? = nil
    ) async throws {
        let vault = vault ?? makeSensitiveVault()
        let records = try await vault.records(reason: "DisplayPilot UI QA Tresor prüfen")
        if !records.contains(where: {
            $0.title == Self.vaultFixtureTitle && $0.sourceExtensionID == Self.vaultFixtureSource
        }) {
            _ = try await vault.saveAutomatically(
                text: "Synthetischer DisplayPilot UI-QA-Tresorinhalt.",
                title: Self.vaultFixtureTitle,
                sourceExtensionID: Self.vaultFixtureSource,
                sourceWebURL: nil
            )
        }

        if ProcessInfo.processInfo.arguments.contains("--ui-qa-vault-full") {
            // Lab-only: fill the vault so a move must be refused, never evict.
            var current = try await vault.records(reason: "DisplayPilot UI QA Tresor füllen")
            var index = current.count
            while current.count < SensitiveClipboardVaultService.maximumRecords {
                _ = try await vault.saveAutomatically(
                    text: "Synthetischer QA-Füllinhalt \(index)",
                    title: "QA-Füllung \(index)",
                    sourceExtensionID: Self.vaultFixtureSource,
                    sourceWebURL: nil
                )
                index += 1
                current = try await vault.records(reason: "DisplayPilot UI QA Tresor füllen")
            }
        }

        let marker = rootDirectory.appendingPathComponent("\(Self.vaultSeedVersion).complete")
        try Data(Self.vaultSeedVersion.utf8).write(to: marker, options: .atomic)
        try FileManager.default.setAttributes(
            [.posixPermissions: 0o600],
            ofItemAtPath: marker.path
        )
    }
}
