import Foundation

struct WindowManagementSettings: Codable, Equatable, Sendable {
    static let maximumSnapSpacing = 48.0
    static let maximumCustomSnapPresetCount = 12
    static let maximumWindowTabGroupCount = 12
    static let maximumWindowTabGroupMemberCount = 12
    static let minimumDragToEdgeThreshold = 6.0
    static let maximumDragToEdgeThreshold = 72.0
    static let defaultDragToEdgeActivationDelay = 0.65
    static let minimumDragToEdgeActivationDelay = 0.30
    static let maximumDragToEdgeActivationDelay = 1.50

    var exceptions = WindowAppExceptions()
    var usesSnapSpacing: Bool
    var snapSpacing: Double
    var customSnapPresets: [WindowSnapPreset]
    var isSnapHUDEnabled: Bool
    var isDragToEdgeSnapEnabled: Bool
    var dragToEdgeThreshold: Double
    var dragToEdgeActivationDelay: Double
    var dragToEdgeInstantActivationModifier: WindowDragSnapInstantActivationModifier
    var showsDragToEdgePreview: Bool
    var keepsDragSnapOnStartDisplayWithModifier: Bool
    var isWindowActionClickEnabled: Bool
    var windowActionClickModifier: WindowActionClickModifier
    var isWindowShakeEnabled: Bool
    var isWindowTabGroupsEnabled: Bool
    var isWindowTabGroupDragMergeEnabled: Bool
    var windowTabGroupDragActivationModifier: WindowTabGroupDragActivationModifier
    var showsWindowTabStrip: Bool
    var capturesManualWindowTabGroupFrame: Bool
    var windowTabGroups: [WindowTabGroup]

    init(
        usesSnapSpacing: Bool = false,
        snapSpacing: Double = 12.0,
        customSnapPresets: [WindowSnapPreset] = [],
        isSnapHUDEnabled: Bool = true,
        isDragToEdgeSnapEnabled: Bool = false,
        dragToEdgeThreshold: Double = 18.0,
        dragToEdgeActivationDelay: Double = WindowManagementSettings.defaultDragToEdgeActivationDelay,
        dragToEdgeInstantActivationModifier: WindowDragSnapInstantActivationModifier = .option,
        showsDragToEdgePreview: Bool = true,
        keepsDragSnapOnStartDisplayWithModifier: Bool = true,
        isWindowActionClickEnabled: Bool = true,
        windowActionClickModifier: WindowActionClickModifier = .controlOption,
        isWindowShakeEnabled: Bool = false,
        isWindowTabGroupsEnabled: Bool = false,
        isWindowTabGroupDragMergeEnabled: Bool = true,
        windowTabGroupDragActivationModifier: WindowTabGroupDragActivationModifier = .command,
        showsWindowTabStrip: Bool = true,
        capturesManualWindowTabGroupFrame: Bool = true,
        windowTabGroups: [WindowTabGroup] = []
    ) {
        self.usesSnapSpacing = usesSnapSpacing
        self.snapSpacing = snapSpacing
        self.customSnapPresets = customSnapPresets
        self.isSnapHUDEnabled = isSnapHUDEnabled
        self.isDragToEdgeSnapEnabled = isDragToEdgeSnapEnabled
        self.dragToEdgeThreshold = dragToEdgeThreshold
        self.dragToEdgeActivationDelay = dragToEdgeActivationDelay
        self.dragToEdgeInstantActivationModifier = dragToEdgeInstantActivationModifier
        self.showsDragToEdgePreview = showsDragToEdgePreview
        self.keepsDragSnapOnStartDisplayWithModifier = keepsDragSnapOnStartDisplayWithModifier
        self.isWindowActionClickEnabled = isWindowActionClickEnabled
        self.windowActionClickModifier = windowActionClickModifier
        self.isWindowShakeEnabled = isWindowShakeEnabled
        self.isWindowTabGroupsEnabled = isWindowTabGroupsEnabled
        self.isWindowTabGroupDragMergeEnabled = isWindowTabGroupDragMergeEnabled
        self.windowTabGroupDragActivationModifier = windowTabGroupDragActivationModifier
        self.showsWindowTabStrip = showsWindowTabStrip
        self.capturesManualWindowTabGroupFrame = capturesManualWindowTabGroupFrame
        self.windowTabGroups = windowTabGroups
    }

    var effectiveSnapSpacing: Double {
        usesSnapSpacing ? min(max(snapSpacing, 0), Self.maximumSnapSpacing) : 0
    }

    var effectiveDragToEdgeThreshold: Double {
        min(max(dragToEdgeThreshold, Self.minimumDragToEdgeThreshold), Self.maximumDragToEdgeThreshold)
    }

    var effectiveDragToEdgeActivationDelay: Double {
        guard dragToEdgeActivationDelay.isFinite else {
            return Self.defaultDragToEdgeActivationDelay
        }
        return min(
            max(dragToEdgeActivationDelay, Self.minimumDragToEdgeActivationDelay),
            Self.maximumDragToEdgeActivationDelay
        )
    }

    func normalized() -> WindowManagementSettings {
        var result = WindowManagementSettings(
            usesSnapSpacing: usesSnapSpacing,
            snapSpacing: min(max(snapSpacing, 0), Self.maximumSnapSpacing),
            customSnapPresets: Self.normalizedCustomSnapPresets(customSnapPresets),
            isSnapHUDEnabled: isSnapHUDEnabled,
            isDragToEdgeSnapEnabled: isDragToEdgeSnapEnabled,
            dragToEdgeThreshold: effectiveDragToEdgeThreshold,
            dragToEdgeActivationDelay: effectiveDragToEdgeActivationDelay,
            dragToEdgeInstantActivationModifier: dragToEdgeInstantActivationModifier,
            showsDragToEdgePreview: showsDragToEdgePreview,
            keepsDragSnapOnStartDisplayWithModifier: keepsDragSnapOnStartDisplayWithModifier,
            isWindowActionClickEnabled: isWindowActionClickEnabled,
            windowActionClickModifier: windowActionClickModifier,
            isWindowShakeEnabled: isWindowShakeEnabled,
            isWindowTabGroupsEnabled: isWindowTabGroupsEnabled,
            isWindowTabGroupDragMergeEnabled: isWindowTabGroupDragMergeEnabled,
            windowTabGroupDragActivationModifier: windowTabGroupDragActivationModifier,
            showsWindowTabStrip: showsWindowTabStrip,
            capturesManualWindowTabGroupFrame: capturesManualWindowTabGroupFrame,
            windowTabGroups: Self.normalizedWindowTabGroups(windowTabGroups)
        )
        result.exceptions = exceptions.normalized()
        return result
    }

    private static func normalizedWindowTabGroups(_ groups: [WindowTabGroup]) -> [WindowTabGroup] {
        var groupIDs = Set<String>()
        var members: [WindowTabGroupMember] = []
        var result: [WindowTabGroup] = []
        for candidate in groups {
            guard var group = candidate.normalized(maximumMembers: maximumWindowTabGroupMemberCount),
                  !groupIDs.contains(group.id) else { continue }
            var candidateMembers = members
            group.members.removeAll { member in
                guard !candidateMembers.contains(where: { $0.id == member.id }) else { return true }
                candidateMembers.append(member)
                return false
            }
            guard let normalized = group.normalized(maximumMembers: maximumWindowTabGroupMemberCount) else {
                continue
            }
            groupIDs.insert(normalized.id)
            members = candidateMembers
            result.append(normalized)
            if result.count == maximumWindowTabGroupCount { break }
        }
        return result
    }

    private static func normalizedCustomSnapPresets(_ presets: [WindowSnapPreset]) -> [WindowSnapPreset] {
        var seenIDs = Set<String>()
        var seenFrames = Set<String>()
        var newestFirst: [WindowSnapPreset] = []

        for preset in presets.reversed() {
            let normalized = preset.normalized()
            guard seenIDs.insert(normalized.id).inserted,
                  seenFrames.insert(normalized.frameSignature).inserted
            else {
                continue
            }

            newestFirst.append(normalized)
            if newestFirst.count == maximumCustomSnapPresetCount {
                break
            }
        }

        return newestFirst.reversed()
    }

    enum CodingKeys: String, CodingKey {
        case exceptions
        case usesSnapSpacing
        case snapSpacing
        case customSnapPresets
        case isSnapHUDEnabled
        case isDragToEdgeSnapEnabled
        case dragToEdgeThreshold
        case dragToEdgeActivationDelay
        case dragToEdgeInstantActivationModifier
        case showsDragToEdgePreview
        case keepsDragSnapOnStartDisplayWithModifier
        case isWindowActionClickEnabled
        case windowActionClickModifier
        case isWindowShakeEnabled
        case isWindowTabGroupsEnabled
        case isWindowTabGroupDragMergeEnabled
        case windowTabGroupDragActivationModifier
        case showsWindowTabStrip
        case capturesManualWindowTabGroupFrame
        case windowTabGroups
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            usesSnapSpacing: try container.decodeIfPresent(Bool.self, forKey: .usesSnapSpacing) ?? false,
            snapSpacing: try container.decodeIfPresent(Double.self, forKey: .snapSpacing) ?? 12.0,
            customSnapPresets: try container.decodeIfPresent([WindowSnapPreset].self, forKey: .customSnapPresets) ?? [],
            isSnapHUDEnabled: try container.decodeIfPresent(Bool.self, forKey: .isSnapHUDEnabled) ?? true,
            isDragToEdgeSnapEnabled: try container.decodeIfPresent(Bool.self, forKey: .isDragToEdgeSnapEnabled) ?? false,
            dragToEdgeThreshold: try container.decodeIfPresent(Double.self, forKey: .dragToEdgeThreshold) ?? 18.0,
            dragToEdgeActivationDelay: try container.decodeIfPresent(
                Double.self,
                forKey: .dragToEdgeActivationDelay
            ) ?? Self.defaultDragToEdgeActivationDelay,
            dragToEdgeInstantActivationModifier: try container.decodeIfPresent(
                WindowDragSnapInstantActivationModifier.self,
                forKey: .dragToEdgeInstantActivationModifier
            ) ?? .option,
            showsDragToEdgePreview: try container.decodeIfPresent(Bool.self, forKey: .showsDragToEdgePreview) ?? true,
            keepsDragSnapOnStartDisplayWithModifier: try container.decodeIfPresent(Bool.self, forKey: .keepsDragSnapOnStartDisplayWithModifier) ?? true,
            isWindowActionClickEnabled: try container.decodeIfPresent(Bool.self, forKey: .isWindowActionClickEnabled) ?? true,
            windowActionClickModifier: try container.decodeIfPresent(WindowActionClickModifier.self, forKey: .windowActionClickModifier) ?? .controlOption,
            isWindowShakeEnabled: try container.decodeIfPresent(Bool.self, forKey: .isWindowShakeEnabled) ?? false,
            isWindowTabGroupsEnabled: try container.decodeIfPresent(Bool.self, forKey: .isWindowTabGroupsEnabled) ?? false,
            isWindowTabGroupDragMergeEnabled: try container.decodeIfPresent(
                Bool.self,
                forKey: .isWindowTabGroupDragMergeEnabled
            ) ?? true,
            windowTabGroupDragActivationModifier: try container.decodeIfPresent(
                WindowTabGroupDragActivationModifier.self,
                forKey: .windowTabGroupDragActivationModifier
            ) ?? .command,
            showsWindowTabStrip: try container.decodeIfPresent(Bool.self, forKey: .showsWindowTabStrip) ?? true,
            capturesManualWindowTabGroupFrame: try container.decodeIfPresent(
                Bool.self,
                forKey: .capturesManualWindowTabGroupFrame
            ) ?? true,
            windowTabGroups: try container.decodeIfPresent([WindowTabGroup].self, forKey: .windowTabGroups) ?? []
        )
        exceptions = try container.decodeIfPresent(WindowAppExceptions.self, forKey: .exceptions) ?? .init()
    }
}
