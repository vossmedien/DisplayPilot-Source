import Foundation

struct ColorValue: Codable, Equatable, Sendable {
    var red: Double
    var green: Double
    var blue: Double
    var alpha: Double
    var sourceColorSpace: String

    init(
        red: Double,
        green: Double,
        blue: Double,
        alpha: Double = 1,
        sourceColorSpace: String = "sRGB"
    ) {
        self.red = red.isFinite ? red : 0
        self.green = green.isFinite ? green : 0
        self.blue = blue.isFinite ? blue : 0
        self.alpha = alpha.isFinite ? min(max(alpha, 0), 1) : 1
        self.sourceColorSpace = String(sourceColorSpace.prefix(128))
    }

    var clamped: ColorValue {
        ColorValue(
            red: min(max(red, 0), 1),
            green: min(max(green, 0), 1),
            blue: min(max(blue, 0), 1),
            alpha: alpha,
            sourceColorSpace: sourceColorSpace
        )
    }

    var isExtendedRange: Bool {
        red < 0 || red > 1 || green < 0 || green > 1 || blue < 0 || blue > 1
    }
}

enum ColorTextFormat: String, CaseIterable, Codable, Identifiable, Sendable {
    case hex
    case rgb
    case hsl
    case lch
    case oklch
    case cmyk
    case displayP3

    var id: String { rawValue }

    var displayTitle: String {
        switch self {
        case .hex: "HEX"
        case .rgb: "RGB"
        case .hsl: "HSL"
        case .lch: "LCH"
        case .oklch: "OKLCH"
        case .cmyk: "CMYK"
        case .displayP3: "Display P3"
        }
    }
}

struct ColorFormattingOptions: Codable, Equatable, Sendable {
    var usesUppercaseHex: Bool
    var includesHexPrefix: Bool
    var includesAlphaWhenOpaque: Bool
    var decimalPlaces: Int

    init(
        usesUppercaseHex: Bool = true,
        includesHexPrefix: Bool = true,
        includesAlphaWhenOpaque: Bool = false,
        decimalPlaces: Int = 3
    ) {
        self.usesUppercaseHex = usesUppercaseHex
        self.includesHexPrefix = includesHexPrefix
        self.includesAlphaWhenOpaque = includesAlphaWhenOpaque
        self.decimalPlaces = min(max(decimalPlaces, 0), 6)
    }
}

enum ColorContrastRating: String, Codable, Sendable {
    case fail
    case aaLarge
    case aa
    case aaa
}

struct ColorContrastResult: Equatable, Sendable {
    let ratio: Double
    let normalTextRating: ColorContrastRating
    let largeTextRating: ColorContrastRating
}

struct ColorContrastService: Sendable {
    func contrast(foreground: ColorValue, background: ColorValue) -> ColorContrastResult {
        let composited = composite(foreground.clamped, over: background.clamped)
        let first = relativeLuminance(composited)
        let second = relativeLuminance(background.clamped)
        let ratio = (max(first, second) + 0.05) / (min(first, second) + 0.05)
        return ColorContrastResult(
            ratio: ratio,
            normalTextRating: ratio >= 7 ? .aaa : ratio >= 4.5 ? .aa : .fail,
            largeTextRating: ratio >= 7 ? .aaa : ratio >= 4.5 ? .aa : ratio >= 3 ? .aaLarge : .fail
        )
    }

    private func composite(_ foreground: ColorValue, over background: ColorValue) -> ColorValue {
        let alpha = foreground.alpha + background.alpha * (1 - foreground.alpha)
        guard alpha > 0 else { return ColorValue(red: 0, green: 0, blue: 0, alpha: 0) }
        return ColorValue(
            red: (foreground.red * foreground.alpha + background.red * background.alpha * (1 - foreground.alpha)) / alpha,
            green: (foreground.green * foreground.alpha + background.green * background.alpha * (1 - foreground.alpha)) / alpha,
            blue: (foreground.blue * foreground.alpha + background.blue * background.alpha * (1 - foreground.alpha)) / alpha,
            alpha: alpha
        )
    }

    private func relativeLuminance(_ color: ColorValue) -> Double {
        let linear = [color.red, color.green, color.blue].map(ColorSpaceMath.sRGBToLinear)
        return 0.2126 * linear[0] + 0.7152 * linear[1] + 0.0722 * linear[2]
    }
}
