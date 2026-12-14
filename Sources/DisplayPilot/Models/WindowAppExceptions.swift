import Foundation

struct WindowAppExceptions: Codable, Equatable, Sendable {
    var pauseInFullscreen = false
    var rules: [WindowAppRule] = []

    func normalized() -> Self {
        var seen = Set<String>()
        var result = Self(pauseInFullscreen: pauseInFullscreen)
        for var rule in rules {
            rule.id = rule.id.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !rule.id.isEmpty, rule.id.count <= 255,
                  seen.insert(rule.id.lowercased()).inserted else { continue }
            result.rules.append(rule)
        }
        return result
    }

    func rule(for bundle: String?, fullscreen: Bool = false) -> WindowAppRule {
        if pauseInFullscreen && fullscreen { return WindowAppRule(id: "", gaming: true) }
        guard let bundle, let rule = rules.first(where: { $0.id.caseInsensitiveCompare(bundle) == .orderedSame })
        else { return WindowAppRule(id: "") }
        return rule
    }
}

struct WindowAppRule: Codable, Equatable, Identifiable, Sendable {
    var id: String
    var gaming = false
    var edges = false
    var shake = false
    var groups = false
    var titleClick = false
    var shortcuts = false

    var blocksShortcuts: Bool { gaming || shortcuts }
    var isActive: Bool { blocksShortcuts || edges || shake || groups || titleClick }

    func applying(to base: WindowManagementSettings) -> WindowManagementSettings {
        var result = base
        if gaming || edges {
            result.isDragToEdgeSnapEnabled = false
            result.keepsDragSnapOnStartDisplayWithModifier = false
        }
        if gaming || shake { result.isWindowShakeEnabled = false }
        if gaming || groups {
            result.isWindowTabGroupsEnabled = false
            result.isWindowTabGroupDragMergeEnabled = false
        }
        if gaming || titleClick { result.isWindowActionClickEnabled = false }
        return result
    }
}
