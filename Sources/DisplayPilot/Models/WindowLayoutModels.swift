import Foundation

struct WindowLayoutSnapshot: Identifiable, Codable, Equatable, Sendable {
    var id: String
    var name: String
    var capturedAt: Date
    var windows: [WindowLayoutItem]
    var windowTabGroups: [WindowTabGroup]
    var includesWindowTabGroups: Bool
    var isProtected: Bool
    /// Opt-out for the automatic restore that runs when the layout's monitor
    /// topology is reconnected. Existing layouts stay enabled.
    var autoRestoreEnabled: Bool

    init(
        id: String = UUID().uuidString,
        name: String,
        capturedAt: Date = Date(),
        windows: [WindowLayoutItem] = [],
        windowTabGroups: [WindowTabGroup] = [],
        includesWindowTabGroups: Bool = false,
        isProtected: Bool = false,
        autoRestoreEnabled: Bool = true
    ) {
        self.id = id
        self.name = name
        self.capturedAt = capturedAt
        self.windows = windows
        self.windowTabGroups = windowTabGroups
        self.includesWindowTabGroups = includesWindowTabGroups
        self.isProtected = isProtected
        self.autoRestoreEnabled = autoRestoreEnabled
    }

    private enum CodingKeys: String, CodingKey {
        case id
        case name
        case capturedAt
        case windows
        case windowTabGroups
        case includesWindowTabGroups
        case isProtected
        case autoRestoreEnabled
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try container.decodeIfPresent(String.self, forKey: .id) ?? UUID().uuidString
        self.name = try container.decode(String.self, forKey: .name)
        self.capturedAt = try container.decodeIfPresent(Date.self, forKey: .capturedAt) ?? Date()
        self.windows = try container.decodeIfPresent([WindowLayoutItem].self, forKey: .windows) ?? []
        self.windowTabGroups = try container.decodeIfPresent(
            [WindowTabGroup].self,
            forKey: .windowTabGroups
        ) ?? []
        self.includesWindowTabGroups = try container.decodeIfPresent(
            Bool.self,
            forKey: .includesWindowTabGroups
        ) ?? container.contains(.windowTabGroups)
        self.isProtected = try container.decodeIfPresent(Bool.self, forKey: .isProtected) ?? false
        self.autoRestoreEnabled = try container.decodeIfPresent(
            Bool.self,
            forKey: .autoRestoreEnabled
        ) ?? true
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(name, forKey: .name)
        try container.encode(capturedAt, forKey: .capturedAt)
        try container.encode(windows, forKey: .windows)
        try container.encode(windowTabGroups, forKey: .windowTabGroups)
        try container.encode(includesWindowTabGroups, forKey: .includesWindowTabGroups)
        try container.encode(isProtected, forKey: .isProtected)
        try container.encode(autoRestoreEnabled, forKey: .autoRestoreEnabled)
    }
}

struct WindowLayoutItem: Identifiable, Codable, Equatable, Sendable {
    var id: String
    var appBundleIdentifier: String
    var appName: String?
    var windowTitle: String?
    var titleHash: String?
    var appWindowSlotIndex: Int?
    var normalizedFrame: CodableRect
    var displayID: String?
    var spaceReference: WindowSpaceReference?
    var restorationPolicy: WindowRestorationPolicy

    init(
        id: String = UUID().uuidString,
        appBundleIdentifier: String,
        appName: String? = nil,
        windowTitle: String? = nil,
        titleHash: String? = nil,
        appWindowSlotIndex: Int? = nil,
        normalizedFrame: CodableRect,
        displayID: String? = nil,
        spaceReference: WindowSpaceReference? = nil,
        restorationPolicy: WindowRestorationPolicy = .restoreIfVisible
    ) {
        let legacyTitle = windowTitle?.trimmingCharacters(in: .whitespacesAndNewlines)
        self.id = id
        self.appBundleIdentifier = appBundleIdentifier
        self.appName = appName
        self.windowTitle = nil
        self.titleHash = titleHash ?? legacyTitle.flatMap { title in
            title.isEmpty ? nil : WindowRecoveryService.stableTitleHash(title)
        }
        self.appWindowSlotIndex = appWindowSlotIndex
        self.normalizedFrame = normalizedFrame
        self.displayID = displayID
        self.spaceReference = spaceReference
        self.restorationPolicy = restorationPolicy
    }

    private enum CodingKeys: String, CodingKey {
        case id
        case appBundleIdentifier
        case appName
        case windowTitle
        case titleHash
        case appWindowSlotIndex
        case normalizedFrame
        case displayID
        case spaceReference
        case restorationPolicy
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try container.decodeIfPresent(String.self, forKey: .id) ?? UUID().uuidString
        self.appBundleIdentifier = try container.decode(String.self, forKey: .appBundleIdentifier)
        self.appName = try container.decodeIfPresent(String.self, forKey: .appName)
        let legacyTitle = try container.decodeIfPresent(String.self, forKey: .windowTitle)
        let storedTitleHash = try container.decodeIfPresent(String.self, forKey: .titleHash)
        self.windowTitle = nil
        self.titleHash = legacyTitle.flatMap { title in
            title.isEmpty ? nil : WindowRecoveryService.stableTitleHash(title)
        } ?? storedTitleHash
        self.appWindowSlotIndex = try container.decodeIfPresent(Int.self, forKey: .appWindowSlotIndex)
        self.normalizedFrame = try container.decode(CodableRect.self, forKey: .normalizedFrame)
        self.displayID = try container.decodeIfPresent(String.self, forKey: .displayID)
        self.spaceReference = try container.decodeIfPresent(WindowSpaceReference.self, forKey: .spaceReference)
        self.restorationPolicy = try container.decodeIfPresent(WindowRestorationPolicy.self, forKey: .restorationPolicy) ?? .restoreIfVisible
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(appBundleIdentifier, forKey: .appBundleIdentifier)
        try container.encodeIfPresent(appName, forKey: .appName)
        try container.encodeIfPresent(titleHash, forKey: .titleHash)
        try container.encodeIfPresent(appWindowSlotIndex, forKey: .appWindowSlotIndex)
        try container.encode(normalizedFrame, forKey: .normalizedFrame)
        try container.encodeIfPresent(displayID, forKey: .displayID)
        try container.encodeIfPresent(spaceReference, forKey: .spaceReference)
        try container.encode(restorationPolicy, forKey: .restorationPolicy)
    }
}

enum WindowRestorationPolicy: String, Codable, CaseIterable, Sendable {
    case restoreIfVisible
    case restoreClosestDisplay
    case skipIfMissing

    var title: String {
        switch self {
        case .restoreIfVisible:
            L10n.string("windows.layout.restorePolicy.visible", "Nur sichtbare Displays")
        case .restoreClosestDisplay:
            L10n.string("windows.layout.restorePolicy.closest", "Nächstpassendes Display")
        case .skipIfMissing:
            L10n.string("windows.layout.restorePolicy.skip", "Fehlende Displays überspringen")
        }
    }

    var detail: String {
        switch self {
        case .restoreIfVisible:
            L10n.string("windows.layout.restorePolicy.visible.detail", "Fenster werden nur wiederhergestellt, wenn das gespeicherte Ziel-Display sichtbar ist.")
        case .restoreClosestDisplay:
            L10n.string("windows.layout.restorePolicy.closest.detail", "Fehlt ein Ziel-Display, nutzt DisplayPilot das nächstpassende sichtbare Display.")
        case .skipIfMissing:
            L10n.string("windows.layout.restorePolicy.skip.detail", "Fenster mit fehlendem Ziel-Display werden bewusst übersprungen.")
        }
    }
}
