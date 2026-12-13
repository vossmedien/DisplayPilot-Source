import SwiftUI

struct ClipboardSourceAccent: Equatable, Sendable {
    let paletteIndex: Int

    private static let palette: [(hue: Double, saturation: Double, brightness: Double)] = [
        (0.98, 0.52, 0.95),
        (0.06, 0.55, 0.96),
        (0.13, 0.48, 0.94),
        (0.33, 0.45, 0.88),
        (0.48, 0.50, 0.90),
        (0.56, 0.55, 0.97),
        (0.66, 0.46, 0.96),
        (0.76, 0.42, 0.94),
        (0.89, 0.46, 0.95)
    ]

    static func resolve(
        bundleIdentifier: String?,
        applicationName: String?,
        isSnippet: Bool
    ) -> ClipboardSourceAccent? {
        if isSnippet {
            return ClipboardSourceAccent(paletteIndex: 4)
        }

        guard let sourceKey = normalized(bundleIdentifier) ?? normalized(applicationName) else {
            return nil
        }
        return ClipboardSourceAccent(
            paletteIndex: Int(stableHash(sourceKey) % UInt64(palette.count))
        )
    }

    var color: Color {
        let components = Self.palette[paletteIndex]
        return Color(
            hue: components.hue,
            saturation: components.saturation,
            brightness: components.brightness
        )
    }

    private static func normalized(_ value: String?) -> String? {
        let normalized = value?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return normalized?.isEmpty == false ? normalized : nil
    }

    private static func stableHash(_ value: String) -> UInt64 {
        value.utf8.reduce(14_695_981_039_346_656_037) { hash, byte in
            (hash ^ UInt64(byte)) &* 1_099_511_628_211
        }
    }
}
