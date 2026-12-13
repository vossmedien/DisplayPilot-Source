import Foundation

enum WorkspaceLaunchItemKind: String, CaseIterable, Codable, Identifiable, Sendable {
    case application
    case file
    case folder
    case url

    var id: String { rawValue }

    var title: String {
        switch self {
        case .application: L10n.string("workspace.scene.kind.application", "App")
        case .file: L10n.string("workspace.scene.kind.file", "Datei")
        case .folder: L10n.string("workspace.scene.kind.folder", "Ordner")
        case .url: L10n.string("workspace.scene.kind.url", "Webadresse")
        }
    }
}

struct WorkspaceLaunchItem: Codable, Equatable, Identifiable, Sendable {
    var id: String
    var kind: WorkspaceLaunchItemKind
    var target: String
    var title: String
    var isEnabled: Bool
    var preferredApplicationBundleIdentifier: String?

    init(
        id: String = UUID().uuidString,
        kind: WorkspaceLaunchItemKind,
        target: String,
        title: String = "",
        isEnabled: Bool = true,
        preferredApplicationBundleIdentifier: String? = nil
    ) {
        self.id = id
        self.kind = kind
        self.target = target
        self.title = title
        self.isEnabled = isEnabled
        self.preferredApplicationBundleIdentifier = preferredApplicationBundleIdentifier
    }

    func normalized() -> WorkspaceLaunchItem? {
        let cleanedTarget = target.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanedTarget.isEmpty else { return nil }
        var value = self
        value.id = id.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? UUID().uuidString : id
        value.target = String(cleanedTarget.prefix(2_048))
        value.title = String(title.trimmingCharacters(in: .whitespacesAndNewlines).prefix(120))
        let preferredApp = preferredApplicationBundleIdentifier?.trimmingCharacters(in: .whitespacesAndNewlines)
        value.preferredApplicationBundleIdentifier = preferredApp.map { String($0.prefix(255)) }.flatMap { $0.isEmpty ? nil : $0 }
        return value
    }

    var isSafeSceneTarget: Bool {
        WorkspaceSceneTargetSafetyPolicy.allows(self)
    }
}

enum WorkspaceApplicationActionKind: String, CaseIterable, Codable, Identifiable, Sendable {
    case hide
    case safelyQuit

    var id: String { rawValue }

    var title: String {
        switch self {
        case .hide: L10n.string("workspace.scene.hide", "Ausblenden")
        case .safelyQuit: L10n.string("workspace.scene.safeQuit", "Sicher beenden")
        }
    }
}

struct WorkspaceApplicationAction: Codable, Equatable, Identifiable, Sendable {
    var bundleIdentifier: String
    var displayName: String
    var kind: WorkspaceApplicationActionKind
    var isEnabled: Bool

    var id: String { "\(kind.rawValue):\(bundleIdentifier)" }

    init(
        bundleIdentifier: String,
        displayName: String,
        kind: WorkspaceApplicationActionKind,
        isEnabled: Bool = true
    ) {
        self.bundleIdentifier = bundleIdentifier
        self.displayName = displayName
        self.kind = kind
        self.isEnabled = isEnabled
    }

    func normalized() -> WorkspaceApplicationAction? {
        let identifier = bundleIdentifier.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !identifier.isEmpty, !identifier.contains(where: { $0.isWhitespace }) else { return nil }
        var value = self
        value.bundleIdentifier = String(identifier.prefix(255))
        let cleanedName = displayName.trimmingCharacters(in: .whitespacesAndNewlines)
        value.displayName = String((cleanedName.isEmpty ? identifier : cleanedName).prefix(120))
        return value
    }
}

enum WorkspacePresentationPreference: String, CaseIterable, Codable, Identifiable, Sendable {
    case unchanged
    case deactivate
    case activate

    var id: String { rawValue }

    var title: String {
        switch self {
        case .unchanged: L10n.string("workspace.builder.notChanged", "Wird nicht geändert")
        case .deactivate: L10n.string("workspace.scene.presentationOff", "Deaktivieren")
        case .activate: L10n.string("workspace.scene.presentationOn", "Aktivieren")
        }
    }
}

enum WorkspaceSceneTargetSafetyPolicy {
    private static let allowedURLSchemes: Set<String> = ["http", "https", "mailto"]
    private static let deniedFileExtensions: Set<String> = [
        "alias", "app", "appex", "applescript", "appref-ms", "bash", "bat", "bundle", "cmd", "command",
        "csh", "desktop", "dylib", "fish", "framework", "inetloc", "jar", "js", "jxa", "kext", "ksh", "lnk",
        "lua", "mdimporter", "mjs", "osa", "php", "pl", "plugin", "pkg", "prefpane", "ps1", "py", "pyw",
        "qlgenerator", "rb", "saver", "scpt", "scptd", "sh", "shortcut", "systemextension", "tcl",
        "terminal", "tool", "url", "vb", "vbs", "webloc", "workflow", "xctest", "xpc", "zsh"
    ]
    private static let deniedFileHandlers: Set<String> = [
        "com.apple.automator", "com.apple.scripteditor2", "com.apple.shortcuts", "com.apple.terminal",
        "com.github.wez.wezterm", "com.googlecode.iterm2", "com.mitchellh.ghostty",
        "dev.warp.warp-stable", "net.kovidgoyal.kitty", "org.alacritty"
    ]

    static func allows(_ item: WorkspaceLaunchItem) -> Bool {
        guard !item.target.contains("\0"), !item.target.contains("\n"), !item.target.contains("\r") else {
            return false
        }
        if item.kind == .file || item.kind == .folder {
            let pathExtension = URL(fileURLWithPath: item.target).pathExtension.lowercased()
            guard !deniedFileExtensions.contains(pathExtension) else { return false }
        }
        if item.kind == .file {
            if let handler = item.preferredApplicationBundleIdentifier,
               deniedFileHandlers.contains(handler.lowercased()) { return false }
        }
        guard item.kind == .url else { return true }
        guard let components = URLComponents(string: item.target),
              let scheme = components.scheme?.lowercased(),
              allowedURLSchemes.contains(scheme)
        else {
            return false
        }
        if scheme == "http" || scheme == "https" {
            return components.host?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false
        }
        return !components.path.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}

struct WorkspaceSceneSettings: Codable, Equatable, Sendable {
    var launchItems: [WorkspaceLaunchItem]
    var applicationActions: [WorkspaceApplicationAction]
    var menuBarConfiguration: MenuBarControlSettings?
    var clipboardAppRules: [ClipboardAppRule]?
    var presentationPreference: WorkspacePresentationPreference
    var presentationDuration: TimeInterval?
    var audioOutputDeviceUID: String?
    var focusShortcutName: String?
    /// App volumes this scene sets (e.g. music quieter, mail muted).
    var appVolumeCommands: [AppVolumeAutomationCommand]?

    init(
        launchItems: [WorkspaceLaunchItem] = [],
        applicationActions: [WorkspaceApplicationAction] = [],
        menuBarConfiguration: MenuBarControlSettings? = nil,
        clipboardAppRules: [ClipboardAppRule]? = nil,
        presentationPreference: WorkspacePresentationPreference = .unchanged,
        presentationDuration: TimeInterval? = nil,
        audioOutputDeviceUID: String? = nil,
        focusShortcutName: String? = nil,
        appVolumeCommands: [AppVolumeAutomationCommand]? = nil
    ) {
        self.launchItems = launchItems
        self.applicationActions = applicationActions
        self.menuBarConfiguration = menuBarConfiguration
        self.clipboardAppRules = clipboardAppRules
        self.presentationPreference = presentationPreference
        self.presentationDuration = presentationDuration
        self.audioOutputDeviceUID = audioOutputDeviceUID
        self.focusShortcutName = focusShortcutName
        self.appVolumeCommands = appVolumeCommands
    }

    func normalized() -> WorkspaceSceneSettings {
        var value = self
        value.launchItems = launchItems.compactMap { $0.normalized() }
        value.applicationActions = applicationActions.compactMap { $0.normalized() }
        value.menuBarConfiguration = menuBarConfiguration?.normalized()
        value.clipboardAppRules = clipboardAppRules.map(ClipboardSettings.normalizedRules)
        value.presentationDuration = presentationDuration.map { min(max($0, 60), 8 * 60 * 60) }
        value.audioOutputDeviceUID = Self.cleanedOptional(audioOutputDeviceUID, limit: 512)
        value.focusShortcutName = Self.cleanedOptional(focusShortcutName, limit: 120)
        let commands = (appVolumeCommands ?? []).filter { !$0.bundleIdentifier.isEmpty }.prefix(40)
        value.appVolumeCommands = commands.isEmpty ? nil : Array(commands)
        return value
    }

    var isEmpty: Bool {
        launchItems.isEmpty && applicationActions.isEmpty && menuBarConfiguration == nil &&
            clipboardAppRules == nil && presentationPreference == .unchanged &&
            audioOutputDeviceUID == nil && focusShortcutName == nil && appVolumeCommands == nil
    }

    private static func cleanedOptional(_ value: String?, limit: Int) -> String? {
        guard let cleaned = value?.trimmingCharacters(in: .whitespacesAndNewlines), !cleaned.isEmpty else { return nil }
        return String(cleaned.prefix(limit))
    }
}
