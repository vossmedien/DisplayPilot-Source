@preconcurrency import AVFoundation
import CryptoKit
import Foundation
import RecorderAI
import RecorderCore
import Security

enum RecorderTranscriptionProviderChoice: String, CaseIterable, Codable, Identifiable, Sendable {
    case whisperKit
    case appleSpeech
    case openAI
    case openAICompatible

    var id: String { rawValue }

    var title: String {
        switch self {
        case .whisperKit: "WhisperKit (lokal, präzise)"
        case .appleSpeech: "Apple Speech (lokal, schnell)"
        case .openAI: "OpenAI Audio Transcription"
        case .openAICompatible: "OpenAI-kompatibler Speech-Endpunkt"
        }
    }

    var isCloud: Bool {
        switch self {
        case .whisperKit, .appleSpeech: false
        case .openAI, .openAICompatible: true
        }
    }

    var providerKind: AIProviderKind {
        switch self {
        case .whisperKit: .whisperKit
        case .appleSpeech: .appleSpeech
        case .openAI: .openAI
        case .openAICompatible: .openAICompatible
        }
    }
}

enum RecorderContentProviderChoice: String, CaseIterable, Codable, Identifiable, Sendable {
    case appleFoundationModels
    case openAI
    case anthropic
    case openAICompatible

    var id: String { rawValue }

    var title: String {
        switch self {
        case .appleFoundationModels: "Apple Foundation Models (lokal)"
        case .openAI: "OpenAI"
        case .anthropic: "Anthropic"
        case .openAICompatible: "OpenAI-kompatibles Textmodell"
        }
    }

    var isCloud: Bool { self != .appleFoundationModels }

    var providerKind: AIProviderKind {
        switch self {
        case .appleFoundationModels: .appleFoundationModels
        case .openAI: .openAI
        case .anthropic: .anthropic
        case .openAICompatible: .openAICompatible
        }
    }
}

struct RecorderAISettingsSnapshot: Codable, Equatable, Sendable {
    var transcriptionProvider: RecorderTranscriptionProviderChoice = .whisperKit
    var contentProvider: RecorderContentProviderChoice = .appleFoundationModels
    var inputSourceRawValue = TranscriptionInputSource.microphone.rawValue
    var languageCode = "de-DE"
    var transcriptionEndpoint = "https://api.openai.com/v1"
    var transcriptionModel = "gpt-4o-mini-transcribe"
    var contentEndpoint = "https://api.openai.com/v1"
    var contentModel = "gpt-5-mini"
    var transcriptionConnectionProof: RecorderAIConnectionProof?
    var contentConnectionProof: RecorderAIConnectionProof?
    /// Optional for backward-compatible decoding of existing settings snapshots.
    /// A missing value means enabled so Apple Speech gains the safer local pass by default.
    var transcriptRefinementEnabled: Bool?
    var transcriptGlossary: String?
    /// Existing Apple-Speech users are moved once to the precise local default.
    /// Choosing the fast provider afterwards remains an explicit, persisted choice.
    var localTranscriptionUpgradeVersion: Int? = 1

    var isTranscriptRefinementEnabled: Bool {
        transcriptRefinementEnabled ?? true
    }

    var resolvedTranscriptGlossary: String {
        transcriptGlossary ?? ""
    }
}

struct RecorderAIConnectionProof: Codable, Equatable, Sendable {
    var configurationFingerprint: String
    var capability: String
    var verifiedAt: Date
    var evidence: String
}

enum RecorderAIKeychainError: LocalizedError {
    case keychain(OSStatus)
    case missingSecret
    case invalidSecret

    var errorDescription: String? {
        switch self {
        case .keychain:
            "Der API-Schlüssel konnte nicht sicher in der macOS-Keychain verarbeitet werden."
        case .missingSecret:
            "Für diesen Anbieter ist kein API-Schlüssel in der macOS-Keychain gespeichert."
        case .invalidSecret:
            "Der gespeicherte API-Schlüssel ist ungültig."
        }
    }
}

actor RecorderAIKeychainSecretStore: AISecretProviding {
    func secret(for reference: KeychainSecretReference) async throws -> SensitiveString {
        try SensitiveString(try rawSecret(for: reference))
    }

    func save(_ value: String, for reference: KeychainSecretReference) throws {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let data = trimmed.data(using: .utf8) else {
            throw RecorderAIKeychainError.invalidSecret
        }
        var attributes = baseQuery(reference)
        attributes[kSecValueData] = data
        attributes[kSecAttrAccessible] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        attributes[kSecAttrSynchronizable] = kCFBooleanFalse

        let updateAttributes: [CFString: Any] = [
            kSecValueData: data,
            kSecAttrAccessible: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        ]
        let updateStatus = SecItemUpdate(
            baseQuery(reference) as CFDictionary,
            updateAttributes as CFDictionary
        )
        if updateStatus == errSecItemNotFound {
            let addStatus = SecItemAdd(attributes as CFDictionary, nil)
            guard addStatus == errSecSuccess else { throw RecorderAIKeychainError.keychain(addStatus) }
        } else if updateStatus != errSecSuccess {
            throw RecorderAIKeychainError.keychain(updateStatus)
        }
    }

    func remove(_ reference: KeychainSecretReference) throws {
        let status = SecItemDelete(baseQuery(reference) as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw RecorderAIKeychainError.keychain(status)
        }
    }

    func contains(_ reference: KeychainSecretReference) -> Bool {
        var query = baseQuery(reference)
        query[kSecReturnData] = kCFBooleanFalse
        query[kSecMatchLimit] = kSecMatchLimitOne
        return SecItemCopyMatching(query as CFDictionary, nil) == errSecSuccess
    }

    func rawSecret(for reference: KeychainSecretReference) throws -> String {
        var query = baseQuery(reference)
        query[kSecReturnData] = kCFBooleanTrue
        query[kSecMatchLimit] = kSecMatchLimitOne
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecItemNotFound { throw RecorderAIKeychainError.missingSecret }
        guard status == errSecSuccess else { throw RecorderAIKeychainError.keychain(status) }
        guard let data = result as? Data,
              let value = String(data: data, encoding: .utf8),
              !value.isEmpty
        else { throw RecorderAIKeychainError.invalidSecret }
        return value
    }

    private func baseQuery(_ reference: KeychainSecretReference) -> [CFString: Any] {
        [
            kSecClass: kSecClassGenericPassword,
            kSecAttrService: reference.service,
            kSecAttrAccount: reference.account,
            kSecAttrSynchronizable: kCFBooleanFalse as Any
        ]
    }
}
