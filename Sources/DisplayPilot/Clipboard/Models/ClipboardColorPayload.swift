import Foundation

enum ClipboardColorOutputFormat: String, CaseIterable, Codable, Sendable {
    case hex
    case rgb
    case hsl
    case lch
    case oklch
    case cmyk
    case displayP3

    init?(formattedValue: String) {
        let value = formattedValue.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if value.hasPrefix("#") ||
            value.hasPrefix("0x") ||
            value.range(of: #"^[0-9a-f]{3,8}$"#, options: .regularExpression) != nil {
            self = .hex
        } else if value.hasPrefix("rgb") {
            self = .rgb
        } else if value.hasPrefix("hsl") {
            self = .hsl
        } else if value.hasPrefix("oklch") {
            self = .oklch
        } else if value.hasPrefix("lch") {
            self = .lch
        } else if value.hasPrefix("cmyk") {
            self = .cmyk
        } else if value.hasPrefix("color(display-p3") {
            self = .displayP3
        } else {
            return nil
        }
    }
}

/// Versioned, representation-level metadata for colors captured by DisplayPilot.
///
/// The payload is stored next to a normal text representation so other apps keep
/// receiving an interoperable value while DisplayPilot can render the sampled
/// color independently of the user's configured output format.
struct ClipboardColorPayload: Codable, Equatable, Sendable {
    static let currentVersion = 1
    static let representationTypeIdentifier = "de.vossmedien.DisplayPilot.clipboard-color.v1"

    var version: Int
    var red: Double
    var green: Double
    var blue: Double
    var alpha: Double
    var sourceColorSpaceName: String
    var originalFormattedValue: String
    var outputFormat: ClipboardColorOutputFormat?

    init(
        version: Int = Self.currentVersion,
        red: Double,
        green: Double,
        blue: Double,
        alpha: Double = 1,
        sourceColorSpaceName: String = "sRGB",
        originalFormattedValue: String,
        outputFormat: ClipboardColorOutputFormat? = nil
    ) {
        self.version = max(version, 1)
        self.red = Self.normalizedChannel(red)
        self.green = Self.normalizedChannel(green)
        self.blue = Self.normalizedChannel(blue)
        self.alpha = Self.normalizedAlpha(alpha)
        let colorSpace = sourceColorSpaceName.trimmingCharacters(in: .whitespacesAndNewlines)
        self.sourceColorSpaceName = String((colorSpace.isEmpty ? "sRGB" : colorSpace).prefix(128))
        self.originalFormattedValue = String(originalFormattedValue.prefix(8_192))
        self.outputFormat = outputFormat ?? ClipboardColorOutputFormat(formattedValue: originalFormattedValue)
    }

    var canonicalHex: String {
        let components = [red, green, blue].map { Int(($0 * 255).rounded()) }
        var value = components.map { String(format: "%02X", $0) }.joined()
        if alpha < 0.9995 {
            value += String(format: "%02X", Int((alpha * 255).rounded()))
        }
        return "#\(value)"
    }

    func encodedRepresentation(
        pasteboardItemIndex: Int = 0,
        representationIndex: Int = 0
    ) throws -> ClipboardRepresentation {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return ClipboardRepresentation(
            pasteboardItemIndex: pasteboardItemIndex,
            representationIndex: representationIndex,
            typeIdentifier: Self.representationTypeIdentifier,
            kind: .color,
            data: try encoder.encode(self)
        )
    }

    static func decode(from representation: ClipboardRepresentation) -> ClipboardColorPayload? {
        guard representation.typeIdentifier == representationTypeIdentifier else { return nil }
        return try? JSONDecoder().decode(ClipboardColorPayload.self, from: representation.data)
    }

    private enum CodingKeys: String, CodingKey {
        case version, red, green, blue, alpha
        case sourceColorSpaceName, originalFormattedValue, outputFormat
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let version = try container.decodeIfPresent(Int.self, forKey: .version) ?? Self.currentVersion
        let red = try container.decode(Double.self, forKey: .red)
        let green = try container.decode(Double.self, forKey: .green)
        let blue = try container.decode(Double.self, forKey: .blue)
        let alpha = try container.decodeIfPresent(Double.self, forKey: .alpha) ?? 1
        let sourceColorSpaceName = try container.decodeIfPresent(String.self, forKey: .sourceColorSpaceName) ?? "sRGB"
        let originalFormattedValue = try container.decodeIfPresent(String.self, forKey: .originalFormattedValue) ?? ""
        let outputFormatRawValue = try container.decodeIfPresent(String.self, forKey: .outputFormat)
        self.init(
            version: version,
            red: red,
            green: green,
            blue: blue,
            alpha: alpha,
            sourceColorSpaceName: sourceColorSpaceName,
            originalFormattedValue: originalFormattedValue,
            outputFormat: outputFormatRawValue.flatMap(ClipboardColorOutputFormat.init(rawValue:))
        )
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(version, forKey: .version)
        try container.encode(red, forKey: .red)
        try container.encode(green, forKey: .green)
        try container.encode(blue, forKey: .blue)
        try container.encode(alpha, forKey: .alpha)
        try container.encode(sourceColorSpaceName, forKey: .sourceColorSpaceName)
        try container.encode(originalFormattedValue, forKey: .originalFormattedValue)
        try container.encodeIfPresent(outputFormat?.rawValue, forKey: .outputFormat)
    }

    private static func normalizedChannel(_ value: Double) -> Double {
        value.isFinite ? min(max(value, 0), 1) : 0
    }

    private static func normalizedAlpha(_ value: Double) -> Double {
        value.isFinite ? min(max(value, 0), 1) : 1
    }
}

struct ClipboardColorResolution: Equatable, Sendable {
    var payload: ClipboardColorPayload?
    var originalValue: String
    var wasMigratedFromLegacyRepresentation: Bool
}

struct ClipboardColorPayloadResolver: Sendable {
    private let conversionService = ColorConversionService()

    func resolve(in item: ClipboardItem) -> ClipboardColorResolution? {
        if let payload = item.representations.lazy.compactMap(ClipboardColorPayload.decode).first {
            let storedOriginal = payload.originalFormattedValue
                .trimmingCharacters(in: .whitespacesAndNewlines)
            return ClipboardColorResolution(
                payload: payload,
                originalValue: storedOriginal.isEmpty ? payload.canonicalHex : payload.originalFormattedValue,
                wasMigratedFromLegacyRepresentation: false
            )
        }

        let candidates = legacyCandidates(in: item)
        guard let originalValue = candidates.first else { return nil }
        for candidate in candidates {
            guard let value = try? conversionService.parse(candidate) else { continue }
            let outputFormat = ClipboardColorOutputFormat(formattedValue: candidate)
            return ClipboardColorResolution(
                payload: ClipboardColorPayload(
                    red: value.red,
                    green: value.green,
                    blue: value.blue,
                    alpha: value.alpha,
                    sourceColorSpaceName: outputFormat == .displayP3 ? "Display P3" : value.sourceColorSpace,
                    originalFormattedValue: candidate,
                    outputFormat: outputFormat
                ),
                originalValue: candidate,
                wasMigratedFromLegacyRepresentation: true
            )
        }
        return ClipboardColorResolution(
            payload: nil,
            originalValue: originalValue,
            wasMigratedFromLegacyRepresentation: true
        )
    }

    private func legacyCandidates(in item: ClipboardItem) -> [String] {
        var values: [String] = []
        for representation in item.representations where
            representation.typeIdentifier != ClipboardColorPayload.representationTypeIdentifier &&
            (representation.kind == .color || representation.kind == .plainText) {
            guard let value = representation.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !value.isEmpty,
                  !values.contains(value) else { continue }
            values.append(value)
        }
        if let title = item.title?.trimmingCharacters(in: .whitespacesAndNewlines),
           !title.isEmpty,
           !values.contains(title) {
            values.append(title)
        }
        return values
    }
}
