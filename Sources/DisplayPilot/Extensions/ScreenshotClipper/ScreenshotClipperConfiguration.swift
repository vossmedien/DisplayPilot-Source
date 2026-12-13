import Foundation

struct ScreenshotClipperConfiguration: Equatable, Sendable {
    static let systemShortcutOverrideKey = "replacesSystemScreenshotShortcuts"

    var replacesSystemScreenshotShortcuts: Bool

    init(configuration: [String: ExtensionValue]) {
        replacesSystemScreenshotShortcuts = configuration.bool(Self.systemShortcutOverrideKey) ?? false
    }

    var extensionValues: [String: ExtensionValue] {
        [
            Self.systemShortcutOverrideKey: .bool(replacesSystemScreenshotShortcuts)
        ]
    }
}
