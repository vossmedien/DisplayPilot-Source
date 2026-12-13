import Foundation

struct ASEPaletteCodec: Sendable {
    private static let signature = Data("ASEF".utf8)
    private static let maximumFileBytes = 8 * 1_024 * 1_024
    private static let maximumBlocks = 10_000

    func encode(_ palette: ColorPalette) throws -> Data {
        let colors = Array(palette.colors.prefix(1_000))
        var blocks: [Data] = []
        if !palette.name.isEmpty {
            blocks.append(block(type: 0xC001, payload: encodedName(palette.name)))
        }
        blocks += colors.map(colorBlock)
        if !palette.name.isEmpty {
            blocks.append(block(type: 0xC002, payload: Data()))
        }
        var output = Self.signature
        output.appendUInt16BE(1)
        output.appendUInt16BE(0)
        output.appendUInt32BE(UInt32(blocks.count))
        blocks.forEach { output.append($0) }
        guard output.count <= Self.maximumFileBytes else { throw ASEPaletteError.fileTooLarge }
        return output
    }

    func decode(_ data: Data, fallbackName: String = "ASE") throws -> ColorPalette {
        guard data.count <= Self.maximumFileBytes else { throw ASEPaletteError.fileTooLarge }
        var reader = ASEDataReader(data: data)
        guard try reader.readData(count: 4) == Self.signature else { throw ASEPaletteError.invalidFormat }
        guard try reader.readUInt16BE() == 1 else { throw ASEPaletteError.unsupportedVersion }
        _ = try reader.readUInt16BE()
        let blockCount = Int(try reader.readUInt32BE())
        guard blockCount <= Self.maximumBlocks else { throw ASEPaletteError.fileTooLarge }
        var paletteName = fallbackName
        var colors: [SavedColor] = []

        for _ in 0..<blockCount {
            let type = try reader.readUInt16BE()
            let length = Int(try reader.readUInt32BE())
            guard length <= reader.remainingCount else { throw ASEPaletteError.invalidFormat }
            var payload = ASEDataReader(data: try reader.readData(count: length))
            switch type {
            case 0xC001:
                paletteName = try payload.readName()
            case 0x0001:
                if let color = try decodeColor(&payload) { colors.append(color) }
            default:
                continue
            }
        }
        guard !colors.isEmpty else { throw ASEPaletteError.noColors }
        return ColorPalette(name: paletteName, colors: Array(colors.prefix(1_000)))
    }

    private func colorBlock(_ color: SavedColor) -> Data {
        var payload = encodedName(color.name ?? color.formattedValue)
        payload.append(Data("RGB ".utf8))
        payload.appendFloat32BE(Float(color.value.clamped.red))
        payload.appendFloat32BE(Float(color.value.clamped.green))
        payload.appendFloat32BE(Float(color.value.clamped.blue))
        payload.appendUInt16BE(0)
        return block(type: 0x0001, payload: payload)
    }

    private func decodeColor(_ reader: inout ASEDataReader) throws -> SavedColor? {
        let name = try reader.readName()
        let model = String(data: try reader.readData(count: 4), encoding: .ascii) ?? ""
        let value: ColorValue
        switch model {
        case "RGB ":
            value = ColorValue(
                red: Double(try reader.readFloat32BE()),
                green: Double(try reader.readFloat32BE()),
                blue: Double(try reader.readFloat32BE())
            )
        case "CMYK":
            let c = Double(try reader.readFloat32BE())
            let m = Double(try reader.readFloat32BE())
            let y = Double(try reader.readFloat32BE())
            let k = Double(try reader.readFloat32BE())
            value = ColorValue(red: (1 - c) * (1 - k), green: (1 - m) * (1 - k), blue: (1 - y) * (1 - k))
        case "Gray":
            let gray = Double(try reader.readFloat32BE())
            value = ColorValue(red: gray, green: gray, blue: gray)
        default:
            return nil
        }
        guard reader.remainingCount >= 2 else { throw ASEPaletteError.invalidFormat }
        _ = try reader.readUInt16BE()
        let formatted = ColorConversionService().format(value, as: .hex)
        return SavedColor(name: name.isEmpty ? nil : name, value: value, formattedValue: formatted)
    }

    private func encodedName(_ name: String) -> Data {
        let bounded = String(name.prefix(255))
        let utf16 = Array(bounded.utf16) + [0]
        var data = Data()
        data.appendUInt16BE(UInt16(utf16.count))
        utf16.forEach { data.appendUInt16BE($0) }
        return data
    }

    private func block(type: UInt16, payload: Data) -> Data {
        var data = Data()
        data.appendUInt16BE(type)
        data.appendUInt32BE(UInt32(payload.count))
        data.append(payload)
        return data
    }
}

enum ASEPaletteError: LocalizedError, Equatable {
    case invalidFormat
    case unsupportedVersion
    case fileTooLarge
    case noColors

    var errorDescription: String? {
        switch self {
        case .invalidFormat: L10n.string("extension.color.ase.invalid", "Die ASE-Datei ist ungültig.")
        case .unsupportedVersion: L10n.string("extension.color.ase.version", "Diese ASE-Version wird nicht unterstützt.")
        case .fileTooLarge: L10n.string("extension.color.ase.large", "Die ASE-Datei ist zu groß.")
        case .noColors: L10n.string("extension.color.ase.empty", "Die ASE-Datei enthält keine unterstützten Farben.")
        }
    }
}

private struct ASEDataReader {
    let data: Data
    var offset = 0
    var remainingCount: Int { data.count - offset }

    mutating func readData(count: Int) throws -> Data {
        guard count >= 0, count <= remainingCount else { throw ASEPaletteError.invalidFormat }
        defer { offset += count }
        return data.subdata(in: offset..<(offset + count))
    }

    mutating func readUInt16BE() throws -> UInt16 {
        let value = try readData(count: 2)
        return value.reduce(UInt16(0)) { ($0 << 8) | UInt16($1) }
    }

    mutating func readUInt32BE() throws -> UInt32 {
        let value = try readData(count: 4)
        return value.reduce(UInt32(0)) { ($0 << 8) | UInt32($1) }
    }

    mutating func readFloat32BE() throws -> Float {
        Float(bitPattern: try readUInt32BE())
    }

    mutating func readName() throws -> String {
        let count = Int(try readUInt16BE())
        guard count > 0, count <= 256, count * 2 <= remainingCount else { throw ASEPaletteError.invalidFormat }
        var values: [UInt16] = []
        values.reserveCapacity(count)
        for _ in 0..<count { values.append(try readUInt16BE()) }
        if values.last == 0 { values.removeLast() }
        return String(decoding: values, as: UTF16.self)
    }
}

private extension Data {
    mutating func appendUInt16BE(_ value: UInt16) {
        append(UInt8((value >> 8) & 0xFF))
        append(UInt8(value & 0xFF))
    }

    mutating func appendUInt32BE(_ value: UInt32) {
        append(UInt8((value >> 24) & 0xFF))
        append(UInt8((value >> 16) & 0xFF))
        append(UInt8((value >> 8) & 0xFF))
        append(UInt8(value & 0xFF))
    }

    mutating func appendFloat32BE(_ value: Float) {
        appendUInt32BE(value.bitPattern)
    }
}
