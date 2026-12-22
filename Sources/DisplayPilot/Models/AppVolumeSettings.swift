import Foundation

/// Remembered per-app volume and output. Only apps the user changed are stored;
/// every other app plays untouched at 100 % on the macOS output.
struct AppVolumeSetting: Codable, Equatable, Sendable {
    /// Perceptual level, 0...maximumLevel (1 = unchanged).
    var level: Double = 1
    var isMuted = false
    /// Last known display name, to list the app while it is not running.
    var name: String
    /// Own output device; nil follows the macOS output ("Wie System").
    var outputDeviceUID: String? = nil
    /// Last known device name, to show the choice while it is disconnected.
    var outputDeviceName: String? = nil

    /// Level or mute differ from the untouched app.
    var isAdjusted: Bool { isMuted || abs(level - 1) > 0.005 }
    /// Worth remembering: adjusted or sent to its own device.
    var isRemembered: Bool { isAdjusted || outputDeviceUID != nil }
}

struct AppVolumeSettings: Codable, Equatable, Sendable {
    static let standardMaximumLevel = 1.0
    static let boostedMaximumLevel = 1.5
    static let maximumRememberedApps = 200

    /// Allows levels above 100 % (with a soft limiter against clipping).
    var allowsBoost = false
    /// Own menu bar icon that opens the mixer directly.
    var showsMenuBarItem = true
    var byBundleIdentifier: [String: AppVolumeSetting] = [:]

    init() {}

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        allowsBoost = try container.decodeIfPresent(Bool.self, forKey: .allowsBoost) ?? false
        showsMenuBarItem = try container.decodeIfPresent(Bool.self, forKey: .showsMenuBarItem) ?? true
        byBundleIdentifier = try container.decodeIfPresent(
            [String: AppVolumeSetting].self, forKey: .byBundleIdentifier
        ) ?? [:]
    }

    var maximumLevel: Double { allowsBoost ? Self.boostedMaximumLevel : Self.standardMaximumLevel }

    /// Clamps levels to the allowed range, drops unchanged and malformed
    /// entries and bounds the list.
    func normalized() -> AppVolumeSettings {
        var result = self
        result.byBundleIdentifier = [:]
        for (bundleIdentifier, setting) in byBundleIdentifier {
            let key = bundleIdentifier.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !key.isEmpty, setting.level.isFinite else { continue }
            var clamped = setting
            clamped.level = min(max(setting.level, 0), maximumLevel)
            if clamped.outputDeviceUID?.isEmpty == true { clamped.outputDeviceUID = nil }
            if clamped.outputDeviceUID == nil { clamped.outputDeviceName = nil }
            guard clamped.isRemembered else { continue }
            result.byBundleIdentifier[key] = clamped
        }
        // Older monitors exposed the Simulator responsibility helper as an app.
        // Keep the user's level/mute choice when switching to the visible host.
        if var simulator = result.byBundleIdentifier.removeValue(forKey: "com.apple.CoreSimulator.SimulatorTrampoline"),
           result.byBundleIdentifier["com.apple.iphonesimulator"] == nil {
            simulator.name = "Simulator"
            result.byBundleIdentifier["com.apple.iphonesimulator"] = simulator
        }
        if result.byBundleIdentifier.count > Self.maximumRememberedApps {
            let kept = result.byBundleIdentifier.keys.sorted().prefix(Self.maximumRememberedApps)
            result.byBundleIdentifier = result.byBundleIdentifier.filter { kept.contains($0.key) }
        }
        return result
    }
}
