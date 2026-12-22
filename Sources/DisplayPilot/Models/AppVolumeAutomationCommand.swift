import Foundation

/// What an automation, scene or shortcut does to one app's volume.
struct AppVolumeAutomationCommand: Codable, Equatable, Hashable, Sendable {
    enum Mode: String, Codable, CaseIterable, Identifiable, Sendable {
        case setLevel
        case mute
        case unmute
        case reset

        var id: String { rawValue }

        var title: String {
            switch self {
            case .setLevel: L10n.string("appVolume.command.setLevel", "Lautstärke festlegen")
            case .mute: L10n.string("appVolume.command.mute", "Stumm schalten")
            case .unmute: L10n.string("appVolume.command.unmute", "Ton wieder an")
            case .reset: L10n.string("appVolume.command.reset", "Zurücksetzen")
            }
        }
    }

    var bundleIdentifier: String
    var appName: String
    var mode: Mode
    /// Perceptual level for `.setLevel`, 0...1.5.
    var level: Double

    static let placeholder = AppVolumeAutomationCommand(bundleIdentifier: "", appName: "", mode: .setLevel, level: 0.5)

    var summary: String {
        let name = appName.isEmpty ? bundleIdentifier : appName
        switch mode {
        case .setLevel:
            return L10n.format("appVolume.command.summary.level", "%@ auf %d Prozent", name, Int((level * 100).rounded()))
        case .mute: return L10n.format("appVolume.command.summary.mute", "%@ stumm schalten", name)
        case .unmute: return L10n.format("appVolume.command.summary.unmute", "Ton für %@ wieder an", name)
        case .reset: return L10n.format("appVolume.command.summary.reset", "%@ zurücksetzen", name)
        }
    }
}

extension AppVolumeStore {
    /// Applies an automation, scene or shortcut command; false when the
    /// feature is off or the command names no app.
    @discardableResult
    func apply(_ command: AppVolumeAutomationCommand) -> Bool {
        guard isAvailable, !command.bundleIdentifier.isEmpty else { return false }
        let name = command.appName.isEmpty ? command.bundleIdentifier : command.appName
        switch command.mode {
        case .setLevel:
            setLevel(min(max(command.level, 0), settings.maximumLevel), for: command.bundleIdentifier, name: name)
        case .mute:
            if !isMuted(command.bundleIdentifier) { toggleMute(command.bundleIdentifier, name: name) }
        case .unmute:
            if isMuted(command.bundleIdentifier) { toggleMute(command.bundleIdentifier, name: name) }
        case .reset:
            reset(command.bundleIdentifier)
        }
        return true
    }

    /// Whether the current settings show the command's effect.
    func reflects(_ command: AppVolumeAutomationCommand) -> Bool {
        switch command.mode {
        case .setLevel:
            abs(level(for: command.bundleIdentifier) - min(max(command.level, 0), settings.maximumLevel)) < 0.005
                && !isMuted(command.bundleIdentifier)
        case .mute: isMuted(command.bundleIdentifier)
        case .unmute: !isMuted(command.bundleIdentifier)
        case .reset: settings.byBundleIdentifier[command.bundleIdentifier]?.isAdjusted != true
        }
    }

    /// Restores a previous mixer state (scene undo).
    func replaceSettings(_ previous: AppVolumeSettings) {
        var next = previous
        next.showsMenuBarItem = settings.showsMenuBarItem
        // Scenes never set output devices, so undo keeps the current choices.
        for bundle in Set(next.byBundleIdentifier.keys).union(settings.byBundleIdentifier.keys) {
            let current = settings.byBundleIdentifier[bundle]
            var setting = next.byBundleIdentifier[bundle] ?? AppVolumeSetting(name: current?.name ?? bundle)
            setting.outputDeviceUID = current?.outputDeviceUID
            setting.outputDeviceName = current?.outputDeviceName
            next.byBundleIdentifier[bundle] = setting.isRemembered ? setting : nil
        }
        applyingReplacement(next)
    }

    /// Apps offered when choosing a target: playing, running audio clients and remembered ones.
    var selectableApps: [(bundleIdentifier: String, name: String)] {
        var seen = Set<String>()
        var result: [(String, String)] = []
        for source in sources where seen.insert(source.bundleIdentifier).inserted {
            result.append((source.bundleIdentifier, source.name))
        }
        for (bundle, setting) in settings.byBundleIdentifier where seen.insert(bundle).inserted {
            result.append((bundle, setting.name))
        }
        return result.sorted { $0.1.localizedStandardCompare($1.1) == .orderedAscending }
    }
}
