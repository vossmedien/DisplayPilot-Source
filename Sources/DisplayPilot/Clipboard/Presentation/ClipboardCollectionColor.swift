import SwiftUI

extension ClipboardCollection {
    var displayColor: Color {
        let hex = colorHex.trimmingCharacters(in: CharacterSet(charactersIn: "#"))
        guard hex.count == 6, let value = UInt64(hex, radix: 16) else { return Color.accentColor }
        return Color(
            red: Double((value >> 16) & 0xFF) / 255,
            green: Double((value >> 8) & 0xFF) / 255,
            blue: Double(value & 0xFF) / 255
        )
    }

    var displaySystemImage: String? {
        iconKind == .sfSymbol ? iconValue : nil
    }

    var displayEmoji: String? {
        iconKind == .emoji ? iconValue : nil
    }
}
