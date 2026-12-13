import Foundation

indirect enum ExtensionValue: Codable, Equatable, Sendable {
    case string(String)
    case bool(Bool)
    case integer(Int64)
    case number(Double)
    case array([ExtensionValue])
    case object([String: ExtensionValue])
    case null

    private enum CodingKeys: String, CodingKey {
        case type, string, bool, integer, number, array, object
    }

    private enum Kind: String, Codable {
        case string, bool, integer, number, array, object, null
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        switch try container.decode(Kind.self, forKey: .type) {
        case .string: self = .string(try container.decode(String.self, forKey: .string))
        case .bool: self = .bool(try container.decode(Bool.self, forKey: .bool))
        case .integer: self = .integer(try container.decode(Int64.self, forKey: .integer))
        case .number: self = .number(try container.decode(Double.self, forKey: .number))
        case .array: self = .array(try container.decode([ExtensionValue].self, forKey: .array))
        case .object: self = .object(try container.decode([String: ExtensionValue].self, forKey: .object))
        case .null: self = .null
        }
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .string(let value):
            try container.encode(Kind.string, forKey: .type)
            try container.encode(value, forKey: .string)
        case .bool(let value):
            try container.encode(Kind.bool, forKey: .type)
            try container.encode(value, forKey: .bool)
        case .integer(let value):
            try container.encode(Kind.integer, forKey: .type)
            try container.encode(value, forKey: .integer)
        case .number(let value):
            try container.encode(Kind.number, forKey: .type)
            try container.encode(value, forKey: .number)
        case .array(let value):
            try container.encode(Kind.array, forKey: .type)
            try container.encode(value, forKey: .array)
        case .object(let value):
            try container.encode(Kind.object, forKey: .type)
            try container.encode(value, forKey: .object)
        case .null:
            try container.encode(Kind.null, forKey: .type)
        }
    }

    func normalized(depth: Int = 0) -> ExtensionValue? {
        guard depth <= ExtensionPlatformLimits.maximumConfigurationDepth else { return nil }
        switch self {
        case .string(let value):
            return .string(String(value.prefix(ExtensionPlatformLimits.maximumStringCharacters)))
        case .number(let value):
            return value.isFinite ? .number(value) : nil
        case .array(let values):
            let bounded = Array(values.prefix(ExtensionPlatformLimits.maximumCollectionElements))
            let normalized = bounded.compactMap { $0.normalized(depth: depth + 1) }
            return normalized.count == bounded.count ? .array(normalized) : nil
        case .object(let values):
            let pairs = values.sorted(by: { $0.key < $1.key })
                .prefix(ExtensionPlatformLimits.maximumCollectionElements)
                .compactMap { key, value -> (String, ExtensionValue)? in
                    let boundedKey = String(key.prefix(ExtensionPlatformLimits.maximumKeyCharacters))
                    guard !boundedKey.isEmpty,
                          let normalized = value.normalized(depth: depth + 1)
                    else { return nil }
                    return (boundedKey, normalized)
                }
            guard pairs.count == min(values.count, ExtensionPlatformLimits.maximumCollectionElements) else { return nil }
            return .object(Dictionary(uniqueKeysWithValues: pairs))
        case .bool, .integer, .null:
            return self
        }
    }
}

enum ExtensionPlatformLimits {
    static let maximumConfigurationEntries = 64
    static let maximumCollectionElements = 64
    static let maximumConfigurationDepth = 4
    static let maximumStringCharacters = 8_192
    static let maximumKeyCharacters = 128
    static let maximumCommandPayloadBytes = 128 * 1_024
    static let maximumStoredRecordBytes = 2 * 1_024 * 1_024
}
