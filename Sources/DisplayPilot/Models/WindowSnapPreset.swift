import Foundation

struct WindowSnapPreset: Identifiable, Codable, Equatable, Sendable {
    static let maximumNameLength = 40

    var id: String
    var name: String
    var normalizedFrame: CodableRect

    init(
        id: String = UUID().uuidString,
        name: String,
        normalizedFrame: CodableRect
    ) {
        self.id = id
        self.name = name
        self.normalizedFrame = normalizedFrame
    }

    var displayName: String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty
            ? L10n.string("windows.customSnap.untitled", "Eigene Position")
            : trimmed
    }

    func normalized() -> WindowSnapPreset {
        WindowSnapPreset(
            id: id.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? UUID().uuidString : id,
            name: String(displayName.prefix(Self.maximumNameLength)),
            normalizedFrame: Self.clamped(normalizedFrame)
        )
    }

    private static func clamped(_ rect: CodableRect) -> CodableRect {
        let width = min(max(rect.width, 0.12), 1)
        let height = min(max(rect.height, 0.12), 1)
        return CodableRect(
            x: min(max(rect.x, 0), 1 - width),
            y: min(max(rect.y, 0), 1 - height),
            width: width,
            height: height
        )
    }
}
