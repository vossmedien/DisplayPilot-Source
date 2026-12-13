import Foundation

public enum LocalProviderAvailabilityState: String, Codable, Equatable, Sendable {
    case available
    case modelDownloadRequired
    case permissionRequired
    case unsupportedLanguage
    case deviceIneligible
    case featureDisabled
    case modelNotReady
    case unavailable
}

public struct LocalProviderAvailability: Codable, Equatable, Sendable {
    public var state: LocalProviderAvailabilityState
    public var provider: AIProviderKind
    public var languageCode: String?

    public init(
        state: LocalProviderAvailabilityState,
        provider: AIProviderKind,
        languageCode: String? = nil
    ) {
        self.state = state
        self.provider = provider
        self.languageCode = languageCode
    }

    public var isAvailable: Bool { state == .available }
}
