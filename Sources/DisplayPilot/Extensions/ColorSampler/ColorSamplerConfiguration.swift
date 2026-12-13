import Foundation

struct ColorSamplerConfiguration: Equatable, Sendable {
    var outputFormat: ColorTextFormat
    var formatting: ColorFormattingOptions
    var storesInClipboardHistory: Bool
    var maximumRecentColors: Int

    init(configuration: [String: ExtensionValue]) {
        outputFormat = configuration.string("outputFormat").flatMap(ColorTextFormat.init(rawValue:)) ?? .hex
        formatting = ColorFormattingOptions(
            usesUppercaseHex: configuration.bool("usesUppercaseHex") ?? true,
            includesHexPrefix: configuration.bool("includesHexPrefix") ?? true,
            includesAlphaWhenOpaque: configuration.bool("includesAlphaWhenOpaque") ?? false,
            decimalPlaces: Int(configuration.integer("decimalPlaces") ?? 3)
        )
        storesInClipboardHistory = configuration.bool("storesInClipboardHistory") ?? true
        maximumRecentColors = min(max(Int(configuration.integer("maximumRecentColors") ?? 50), 10), 200)
    }

    var extensionValues: [String: ExtensionValue] {
        [
            "outputFormat": .string(outputFormat.rawValue),
            "usesUppercaseHex": .bool(formatting.usesUppercaseHex),
            "includesHexPrefix": .bool(formatting.includesHexPrefix),
            "includesAlphaWhenOpaque": .bool(formatting.includesAlphaWhenOpaque),
            "decimalPlaces": .integer(Int64(formatting.decimalPlaces)),
            "storesInClipboardHistory": .bool(storesInClipboardHistory),
            "maximumRecentColors": .integer(Int64(maximumRecentColors))
        ]
    }
}

struct SavedColor: Codable, Equatable, Identifiable, Sendable {
    var id: String
    var name: String?
    var value: ColorValue
    var formattedValue: String
    var createdAt: Date
    var isPinned: Bool

    init(
        id: String = UUID().uuidString,
        name: String? = nil,
        value: ColorValue,
        formattedValue: String,
        createdAt: Date = Date(),
        isPinned: Bool = false
    ) {
        self.id = id
        self.name = name
        self.value = value
        self.formattedValue = formattedValue
        self.createdAt = createdAt
        self.isPinned = isPinned
    }
}

struct ColorPalette: Codable, Equatable, Identifiable, Sendable {
    var id: String
    var name: String
    var colors: [SavedColor]
    var createdAt: Date
    var updatedAt: Date

    init(
        id: String = UUID().uuidString,
        name: String,
        colors: [SavedColor] = [],
        createdAt: Date = Date(),
        updatedAt: Date = Date()
    ) {
        self.id = id
        self.name = String(name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(120))
        self.colors = Array(colors.prefix(1_000))
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }
}
