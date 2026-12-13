import Foundation

enum FeatureCenterTextSize: Int, CaseIterable, Codable, Identifiable, Sendable {
    case standard = 100
    case large = 125
    case larger = 150
    case extraLarge = 175
    case maximum = 200

    var id: Int { rawValue }
    var scale: CGFloat { CGFloat(rawValue) / 100 }
    var title: String { "\(rawValue) %" }
    var usesStackedControls: Bool { rawValue >= 150 }
    var increased: Self { Self(rawValue: rawValue + 25) ?? self }
    var decreased: Self { Self(rawValue: rawValue - 25) ?? self }

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        let value = (try? container.decode(Int.self)) ?? Self.standard.rawValue
        self = Self(rawValue: value) ?? .standard
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rawValue)
    }
}
