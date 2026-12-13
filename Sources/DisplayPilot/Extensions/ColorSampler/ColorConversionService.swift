import Foundation

struct ColorConversionService: Sendable {
    func format(
        _ value: ColorValue,
        as format: ColorTextFormat,
        options: ColorFormattingOptions = ColorFormattingOptions()
    ) -> String {
        switch format {
        case .hex: formatHex(value, options: options)
        case .rgb: formatRGB(value, options: options)
        case .hsl: formatHSL(value, options: options)
        case .lch: formatLCH(value, options: options)
        case .oklch: formatOKLCH(value, options: options)
        case .cmyk: formatCMYK(value, options: options)
        case .displayP3: formatDisplayP3(value, options: options)
        }
    }

    func parse(_ input: String) throws -> ColorValue {
        let value = input.trimmingCharacters(in: .whitespacesAndNewlines)
        if value.hasPrefix("#") || value.range(of: #"^[0-9A-Fa-f]{3,8}$"#, options: .regularExpression) != nil {
            return try parseHex(value)
        }
        let lowercase = value.lowercased()
        if lowercase.hasPrefix("rgb") { return try parseRGB(value) }
        if lowercase.hasPrefix("hsl") { return try parseHSL(value) }
        if lowercase.hasPrefix("oklch") { return try parseOKLCH(value) }
        if lowercase.hasPrefix("lch") { return try parseLCH(value) }
        if lowercase.hasPrefix("cmyk") { return try parseCMYK(value) }
        if lowercase.hasPrefix("color(display-p3") { return try parseDisplayP3(value) }
        throw ColorConversionError.unsupportedFormat
    }

    private func formatHex(_ value: ColorValue, options: ColorFormattingOptions) -> String {
        let color = value.clamped
        let components = [color.red, color.green, color.blue].map { Int(($0 * 255).rounded()) }
        var result = components.map { String(format: "%02X", $0) }.joined()
        if options.includesAlphaWhenOpaque || color.alpha < 0.9995 {
            result += String(format: "%02X", Int((color.alpha * 255).rounded()))
        }
        if !options.usesUppercaseHex { result = result.lowercased() }
        return options.includesHexPrefix ? "#\(result)" : result
    }

    private func formatRGB(_ value: ColorValue, options: ColorFormattingOptions) -> String {
        let color = value.clamped
        let components = [color.red, color.green, color.blue].map { Int(($0 * 255).rounded()) }
        let alpha = alphaSuffix(color.alpha, options: options)
        return "rgb(\(components[0]) \(components[1]) \(components[2])\(alpha))"
    }

    private func formatHSL(_ value: ColorValue, options: ColorFormattingOptions) -> String {
        let hsl = rgbToHSL(value.clamped)
        return "hsl(\(number(hsl.h, places: 1)) \(number(hsl.s * 100, places: 1))% \(number(hsl.l * 100, places: 1))%\(alphaSuffix(value.alpha, options: options)))"
    }

    private func formatLCH(_ value: ColorValue, options: ColorFormattingOptions) -> String {
        let xyz65 = ColorSpaceMath.sRGBToXYZD65(value)
        let xyz50 = ColorSpaceMath.xyzD65ToD50(x: xyz65.x, y: xyz65.y, z: xyz65.z)
        let lab = ColorSpaceMath.xyzD50ToLab(x: xyz50.x, y: xyz50.y, z: xyz50.z)
        let chroma = hypot(lab.a, lab.b)
        let hue = normalizedDegrees(atan2(lab.b, lab.a) * 180 / .pi)
        return "lch(\(number(lab.l, places: options.decimalPlaces))% \(number(chroma, places: options.decimalPlaces)) \(number(hue, places: options.decimalPlaces))\(alphaSuffix(value.alpha, options: options)))"
    }

    private func formatOKLCH(_ value: ColorValue, options: ColorFormattingOptions) -> String {
        let lab = ColorSpaceMath.sRGBToOKLab(value)
        let chroma = hypot(lab.a, lab.b)
        let hue = normalizedDegrees(atan2(lab.b, lab.a) * 180 / .pi)
        return "oklch(\(number(lab.l * 100, places: options.decimalPlaces))% \(number(chroma, places: options.decimalPlaces)) \(number(hue, places: options.decimalPlaces))\(alphaSuffix(value.alpha, options: options)))"
    }

    private func formatCMYK(_ value: ColorValue, options: ColorFormattingOptions) -> String {
        let color = value.clamped
        let black = 1 - max(color.red, color.green, color.blue)
        let denominator = max(1 - black, .leastNonzeroMagnitude)
        let cyan = black >= 0.999_999 ? 0 : (1 - color.red - black) / denominator
        let magenta = black >= 0.999_999 ? 0 : (1 - color.green - black) / denominator
        let yellow = black >= 0.999_999 ? 0 : (1 - color.blue - black) / denominator
        return "cmyk(\(number(cyan * 100, places: 1))% \(number(magenta * 100, places: 1))% \(number(yellow * 100, places: 1))% \(number(black * 100, places: 1))%\(alphaSuffix(value.alpha, options: options)))"
    }

    private func formatDisplayP3(_ value: ColorValue, options: ColorFormattingOptions) -> String {
        let color = ColorSpaceMath.sRGBToDisplayP3(value).clamped
        return "color(display-p3 \(number(color.red, places: options.decimalPlaces)) \(number(color.green, places: options.decimalPlaces)) \(number(color.blue, places: options.decimalPlaces))\(alphaSuffix(color.alpha, options: options)))"
    }

    private func rgbToHSL(_ color: ColorValue) -> (h: Double, s: Double, l: Double) {
        let maximum = max(color.red, color.green, color.blue)
        let minimum = min(color.red, color.green, color.blue)
        let delta = maximum - minimum
        let lightness = (maximum + minimum) / 2
        guard delta > 0 else { return (0, 0, lightness) }
        let saturation = delta / (1 - abs(2 * lightness - 1))
        let hue: Double
        if maximum == color.red {
            hue = 60 * ((color.green - color.blue) / delta).truncatingRemainder(dividingBy: 6)
        } else if maximum == color.green {
            hue = 60 * ((color.blue - color.red) / delta + 2)
        } else {
            hue = 60 * ((color.red - color.green) / delta + 4)
        }
        return (normalizedDegrees(hue), saturation, lightness)
    }

    private func alphaSuffix(_ alpha: Double, options: ColorFormattingOptions) -> String {
        guard options.includesAlphaWhenOpaque || alpha < 0.9995 else { return "" }
        return " / \(number(alpha, places: options.decimalPlaces))"
    }

    private func number(_ value: Double, places: Int) -> String {
        var text = String(format: "%.*f", places, abs(value) < pow(10, Double(-places)) / 2 ? 0 : value)
        while text.contains("."), text.last == "0" { text.removeLast() }
        if text.last == "." { text.removeLast() }
        return text
    }

}

enum ColorConversionError: LocalizedError {
    case unsupportedFormat
    case invalidValue

    var errorDescription: String? {
        switch self {
        case .unsupportedFormat:
            L10n.string("extension.color.error.unsupportedFormat", "Das Farbformat wird nicht erkannt.")
        case .invalidValue:
            L10n.string("extension.color.error.invalidValue", "Der Farbwert ist ungültig.")
        }
    }
}
