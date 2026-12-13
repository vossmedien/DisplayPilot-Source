import Foundation

public struct RemoteTextAPIStyle: RawRepresentable, Codable, Equatable, Hashable, Sendable {
    public let rawValue: String

    public init(rawValue: String) { self.rawValue = rawValue }

    public static let openAIResponses = Self(rawValue: "openai-responses")
    public static let openAIChatCompletions = Self(rawValue: "openai-chat-completions")
    public static let anthropicMessages = Self(rawValue: "anthropic-messages")

    public init(from decoder: any Decoder) throws {
        self.init(rawValue: try decoder.singleValueContainer().decode(String.self))
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rawValue)
    }
}

public extension RemoteProviderConfiguration {
    var effectiveTextAPIStyle: RemoteTextAPIStyle {
        if let textAPIStyle { return textAPIStyle }
        switch identity.kind {
        case .anthropic: return .anthropicMessages
        case .openAICompatible: return .openAIChatCompletions
        default: return .openAIResponses
        }
    }
}
