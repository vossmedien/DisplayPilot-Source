import AppKit
import Foundation
import UniformTypeIdentifiers

enum UnitTable {
    private struct LinearUnit {
        var dimension: String
        var factor: Double
    }

    private static let linear: [String: LinearUnit] = [
        "mm": .init(dimension: "length", factor: 0.001),
        "cm": .init(dimension: "length", factor: 0.01),
        "m": .init(dimension: "length", factor: 1),
        "km": .init(dimension: "length", factor: 1_000),
        "in": .init(dimension: "length", factor: 0.0254),
        "ft": .init(dimension: "length", factor: 0.3048),
        "yd": .init(dimension: "length", factor: 0.9144),
        "mi": .init(dimension: "length", factor: 1_609.344),
        "mg": .init(dimension: "mass", factor: 0.001),
        "g": .init(dimension: "mass", factor: 1),
        "kg": .init(dimension: "mass", factor: 1_000),
        "oz": .init(dimension: "mass", factor: 28.349_523_125),
        "lb": .init(dimension: "mass", factor: 453.592_37),
        "b": .init(dimension: "data", factor: 1),
        "kb": .init(dimension: "data", factor: 1_000),
        "mb": .init(dimension: "data", factor: 1_000_000),
        "gb": .init(dimension: "data", factor: 1_000_000_000),
        "tb": .init(dimension: "data", factor: 1_000_000_000_000),
        "kib": .init(dimension: "data", factor: 1_024),
        "mib": .init(dimension: "data", factor: 1_048_576),
        "gib": .init(dimension: "data", factor: 1_073_741_824)
    ]

    static func convert(_ value: Double, from source: String, to target: String) -> Double? {
        let sourceKey = normalized(source)
        let targetKey = normalized(target)
        if let temperature = temperature(value, from: sourceKey, to: targetKey) { return temperature }
        guard let sourceUnit = linear[sourceKey],
              let targetUnit = linear[targetKey],
              sourceUnit.dimension == targetUnit.dimension
        else { return nil }
        return value * sourceUnit.factor / targetUnit.factor
    }

    private static func normalized(_ value: String) -> String {
        value.lowercased().replacingOccurrences(of: "°", with: "")
    }

    private static func temperature(_ value: Double, from source: String, to target: String) -> Double? {
        let accepted = Set(["c", "f", "k"])
        guard accepted.contains(source), accepted.contains(target) else { return nil }
        let celsius: Double = switch source {
        case "c": value
        case "f": (value - 32) * 5 / 9
        default: value - 273.15
        }
        return switch target {
        case "c": celsius
        case "f": celsius * 9 / 5 + 32
        default: celsius + 273.15
        }
    }
}

