import CoreGraphics
import Foundation

struct WindowSwitcherExclusionSettings: Codable, Equatable, Sendable {
    static let maximumExcludedApplicationCount = 200

    var hidesSystemUtilities: Bool
    var excludedBundleIdentifiers: [String]

    init(
        hidesSystemUtilities: Bool = true,
        excludedBundleIdentifiers: [String] = []
    ) {
        self.hidesSystemUtilities = hidesSystemUtilities
        self.excludedBundleIdentifiers = excludedBundleIdentifiers
    }

    enum CodingKeys: String, CodingKey {
        case hidesSystemUtilities
        case excludedBundleIdentifiers
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            hidesSystemUtilities: try container.decodeIfPresent(
                Bool.self,
                forKey: .hidesSystemUtilities
            ) ?? true,
            excludedBundleIdentifiers: try container.decodeIfPresent(
                [String].self,
                forKey: .excludedBundleIdentifiers
            ) ?? []
        )
    }

    func normalized() -> WindowSwitcherExclusionSettings {
        let identifiers = Set(excludedBundleIdentifiers.compactMap(Self.normalizedBundleIdentifier))
        return WindowSwitcherExclusionSettings(
            hidesSystemUtilities: hidesSystemUtilities,
            excludedBundleIdentifiers: Array(
                Array(identifiers).sorted().prefix(Self.maximumExcludedApplicationCount)
            )
        )
    }

    var excludedBundleIdentifierSet: Set<String> {
        Set(excludedBundleIdentifiers)
    }

    static func normalizedBundleIdentifier(_ value: String?) -> String? {
        guard let normalized = value?
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased(),
              !normalized.isEmpty,
              normalized.count <= 255,
              normalized.contains("."),
              normalized.unicodeScalars.allSatisfy({
                  CharacterSet.alphanumerics.contains($0) || ".-_".unicodeScalars.contains($0)
              })
        else { return nil }
        return normalized
    }
}

enum WindowSwitcherExclusionReason: String, Codable, Sendable {
    case notificationCenter
    case cursorUIService
    case excludedApplication
    case excludedSessionWindow
}

struct WindowSwitcherSessionWindowIdentity: Hashable, Sendable {
    let itemID: String
    let windowID: CGWindowID?
    let processIdentifier: pid_t
    let bundleIdentifier: String
    let processGeneration: UInt64

    init(item: WindowSwitcherItem) {
        itemID = item.id
        windowID = item.windowID
        processIdentifier = item.processIdentifier
        bundleIdentifier = WindowSwitcherExclusionSettings
            .normalizedBundleIdentifier(item.bundleIdentifier) ?? ""
        processGeneration = item.processGeneration
    }
}

struct WindowSwitcherExclusionContext: Equatable, Sendable {
    let hidesSystemUtilities: Bool
    let excludedBundleIdentifiers: Set<String>
    let excludedSessionWindows: Set<WindowSwitcherSessionWindowIdentity>

    init(
        settings: WindowSwitcherExclusionSettings,
        excludedSessionWindows: Set<WindowSwitcherSessionWindowIdentity> = []
    ) {
        let normalized = settings.normalized()
        hidesSystemUtilities = normalized.hidesSystemUtilities
        excludedBundleIdentifiers = normalized.excludedBundleIdentifierSet
        self.excludedSessionWindows = excludedSessionWindows
    }

    func exclusionReason(for item: WindowSwitcherItem) -> WindowSwitcherExclusionReason? {
        if hidesSystemUtilities,
           let reason = WindowSwitcherEligibilityPolicy.automaticExclusionReason(for: item) {
            return reason
        }
        let bundleIdentifier = WindowSwitcherExclusionSettings
            .normalizedBundleIdentifier(item.bundleIdentifier)
        if let bundleIdentifier, excludedBundleIdentifiers.contains(bundleIdentifier) {
            return .excludedApplication
        }
        if excludedSessionWindows.contains(WindowSwitcherSessionWindowIdentity(item: item)) {
            return .excludedSessionWindow
        }
        return nil
    }
}

enum WindowSwitcherEligibilityPolicy {
    private static let automaticBundleReasons: [String: WindowSwitcherExclusionReason] = [
        "com.apple.notificationcenterui": .notificationCenter,
        "com.apple.textinputui.xpc.cursoruiviewservice": .cursorUIService,
        "com.openai.sky.cuaservice": .cursorUIService
    ]

    static func automaticExclusionReason(
        for item: WindowSwitcherItem
    ) -> WindowSwitcherExclusionReason? {
        guard let bundleIdentifier = WindowSwitcherExclusionSettings
            .normalizedBundleIdentifier(item.bundleIdentifier)
        else { return nil }
        return automaticBundleReasons[bundleIdentifier]
    }
}
