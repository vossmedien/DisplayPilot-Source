import Foundation

extension ColorConversionService {
    func parseHex(_ input: String) throws -> ColorValue {
        let raw = input.trimmingCharacters(in: CharacterSet(charactersIn: "#"))
        let expanded: String
        switch raw.count {
        case 3, 4: expanded = raw.map { "\($0)\($0)" }.joined()
        case 6, 8: expanded = raw
        default: throw ColorConversionError.invalidValue
        }
        guard let number = UInt64(expanded, radix: 16) else { throw ColorConversionError.invalidValue }
        let includesAlpha = expanded.count == 8
        return ColorValue(
            red: Double((number >> (includesAlpha ? 24 : 16)) & 0xFF) / 255,
            green: Double((number >> (includesAlpha ? 16 : 8)) & 0xFF) / 255,
            blue: Double((number >> (includesAlpha ? 8 : 0)) & 0xFF) / 255,
            alpha: includesAlpha ? Double(number & 0xFF) / 255 : 1
        )
    }

    func parseRGB(_ input: String) throws -> ColorValue {
        let values = try components(in: input, function: input.lowercased().hasPrefix("rgba") ? "rgba" : "rgb")
        guard (3...4).contains(values.count) else { throw ColorConversionError.invalidValue }
        let channels = try values.prefix(3).map { try parseChannel($0, maximum: 255) }
        return ColorValue(red: channels[0], green: channels[1], blue: channels[2],
                          alpha: values.count == 4 ? try parseAlpha(values[3]) : 1)
    }

    func parseHSL(_ input: String) throws -> ColorValue {
        let values = try components(in: input, function: input.lowercased().hasPrefix("hsla") ? "hsla" : "hsl")
        guard (3...4).contains(values.count),
              let hue = Double(values[0].replacingOccurrences(of: "deg", with: "", options: .caseInsensitive))
        else { throw ColorConversionError.invalidValue }
        var color = hslToRGB(
            h: normalizedDegrees(hue),
            s: try parsePercentage(values[1]),
            l: try parsePercentage(values[2])
        )
        color.alpha = values.count == 4 ? try parseAlpha(values[3]) : 1
        return color
    }

    func parseLCH(_ input: String) throws -> ColorValue {
        let values = try components(in: input, function: "lch")
        guard (3...4).contains(values.count),
              let lightness = parsePercentOrNumber(values[0], percentScale: 100),
              let chroma = Double(values[1]),
              let hue = Double(values[2].replacingOccurrences(of: "deg", with: "", options: .caseInsensitive))
        else { throw ColorConversionError.invalidValue }
        let radians = hue * .pi / 180
        let xyz50 = ColorSpaceMath.labToXYZD50(l: lightness, a: chroma * cos(radians), b: chroma * sin(radians))
        let xyz65 = ColorSpaceMath.xyzD50ToD65(x: xyz50.x, y: xyz50.y, z: xyz50.z)
        return ColorSpaceMath.xyzD65ToSRGB(
            x: xyz65.x, y: xyz65.y, z: xyz65.z,
            alpha: values.count == 4 ? try parseAlpha(values[3]) : 1
        )
    }

    func parseOKLCH(_ input: String) throws -> ColorValue {
        let values = try components(in: input, function: "oklch")
        guard (3...4).contains(values.count),
              let lightness = parsePercentOrNumber(values[0], percentScale: 1),
              let chroma = Double(values[1]),
              let hue = Double(values[2].replacingOccurrences(of: "deg", with: "", options: .caseInsensitive))
        else { throw ColorConversionError.invalidValue }
        let radians = hue * .pi / 180
        return ColorSpaceMath.okLabToSRGB(
            l: lightness,
            a: chroma * cos(radians),
            b: chroma * sin(radians),
            alpha: values.count == 4 ? try parseAlpha(values[3]) : 1
        )
    }

    func parseCMYK(_ input: String) throws -> ColorValue {
        let values = try components(in: input, function: "cmyk")
        guard (4...5).contains(values.count) else { throw ColorConversionError.invalidValue }
        let cmyk = try values.prefix(4).map(parsePercentage)
        return ColorValue(
            red: (1 - cmyk[0]) * (1 - cmyk[3]),
            green: (1 - cmyk[1]) * (1 - cmyk[3]),
            blue: (1 - cmyk[2]) * (1 - cmyk[3]),
            alpha: values.count == 5 ? try parseAlpha(values[4]) : 1
        )
    }

    func parseDisplayP3(_ input: String) throws -> ColorValue {
        let prefix = "color(display-p3"
        guard input.lowercased().hasPrefix(prefix), input.hasSuffix(")") else {
            throw ColorConversionError.invalidValue
        }
        let start = input.index(input.startIndex, offsetBy: prefix.count)
        let values = splitComponents(String(input[start..<input.index(before: input.endIndex)]))
        guard (3...4).contains(values.count) else { throw ColorConversionError.invalidValue }
        let channels = try values.prefix(3).map { component -> Double in
            guard let value = Double(component) else { throw ColorConversionError.invalidValue }
            return value
        }
        return ColorSpaceMath.displayP3ToSRGB(ColorValue(
            red: channels[0], green: channels[1], blue: channels[2],
            alpha: values.count == 4 ? try parseAlpha(values[3]) : 1,
            sourceColorSpace: "Display P3"
        ))
    }

    func normalizedDegrees(_ value: Double) -> Double {
        let result = value.truncatingRemainder(dividingBy: 360)
        return result < 0 ? result + 360 : result
    }

    private func components(in input: String, function: String) throws -> [String] {
        let prefix = "\(function)("
        guard input.lowercased().hasPrefix(prefix), input.hasSuffix(")") else {
            throw ColorConversionError.invalidValue
        }
        let start = input.index(input.startIndex, offsetBy: prefix.count)
        return splitComponents(String(input[start..<input.index(before: input.endIndex)]))
    }

    private func splitComponents(_ input: String) -> [String] {
        input.replacingOccurrences(of: ",", with: " ")
            .replacingOccurrences(of: "/", with: " ")
            .split(whereSeparator: \.isWhitespace)
            .map(String.init)
    }

    private func parseChannel(_ value: String, maximum: Double) throws -> Double {
        if value.hasSuffix("%") { return try parsePercentage(value) }
        guard let number = Double(value) else { throw ColorConversionError.invalidValue }
        return min(max(number / maximum, 0), 1)
    }

    private func parseAlpha(_ value: String) throws -> Double {
        if value.hasSuffix("%") { return try parsePercentage(value) }
        guard let number = Double(value) else { throw ColorConversionError.invalidValue }
        return min(max(number, 0), 1)
    }

    private func parsePercentage(_ value: String) throws -> Double {
        guard value.hasSuffix("%"), let number = Double(value.dropLast()) else {
            throw ColorConversionError.invalidValue
        }
        return min(max(number / 100, 0), 1)
    }

    private func parsePercentOrNumber(_ value: String, percentScale: Double) -> Double? {
        if value.hasSuffix("%"), let percentage = Double(value.dropLast()) {
            return percentage / 100 * percentScale
        }
        return Double(value)
    }

    private func hslToRGB(h: Double, s: Double, l: Double) -> ColorValue {
        let chroma = (1 - abs(2 * l - 1)) * s
        let segment = h / 60
        let x = chroma * (1 - abs(segment.truncatingRemainder(dividingBy: 2) - 1))
        let components: (Double, Double, Double)
        switch segment {
        case 0..<1: components = (chroma, x, 0)
        case 1..<2: components = (x, chroma, 0)
        case 2..<3: components = (0, chroma, x)
        case 3..<4: components = (0, x, chroma)
        case 4..<5: components = (x, 0, chroma)
        default: components = (chroma, 0, x)
        }
        let match = l - chroma / 2
        return ColorValue(red: components.0 + match, green: components.1 + match, blue: components.2 + match)
    }
}
