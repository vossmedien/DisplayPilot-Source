import AppKit
import Combine
import Foundation

/// One row of the app mixer.
struct AppVolumeEntry: Identifiable, Equatable, Sendable {
    let bundleIdentifier: String
    let name: String
    let isRunning: Bool
    let isPlaying: Bool
    let level: Double
    let isMuted: Bool
    /// The app has its own level but its tap could not start.
    let isUnavailable: Bool
    var outputDeviceUID: String? = nil
    var outputDeviceName: String? = nil

    var id: String { bundleIdentifier }
    var isAdjusted: Bool { isMuted || abs(level - 1) > 0.005 }
}

/// Per-app volume and output: detects playing apps, remembers choices per bundle
/// ID and tells the `AudioRouter` which apps need their own tap. Apps at 100 %
/// on the macOS output are never tapped and keep playing natively.
@MainActor
final class AppVolumeStore: ObservableObject {
    /// Step of the keyboard shortcut and of VoiceOver increments.
    static let keyStep = 0.0625
    /// The app's instance, created at launch (like `MultiOutputAudioStore.shared`).
    static var shared: AppVolumeStore?
    /// Read by the media-key tap off the main actor.
    nonisolated static let keyRoutingActive = MultiOutputAudioStore.ActiveFlag()

    @Published private(set) var sources: [AudioSourceApp] = []
    @Published private(set) var settings: AppVolumeSettings
    @Published var unavailableBundleIdentifiers: Set<String> = []
    /// nil until the devices were read once.
    @Published var outputDevices: [AudioOutputDevice]?
    @Published var failedOutputDeviceUIDs: Set<String> = []
    /// Playing on several devices overrides the apps' own outputs.
    @Published var isOutputPaused = false
    var outputDevicesTask: Task<Void, Never>?
    @Published var peaks: [String: Float] = [:]

    let settingsStore: DisplayPilotSettingsStore
    let router: AudioRouter
    let monitor: AudioProcessMonitor
    private let featureAccess: () -> Bool
    private var settingsObserver: AnyCancellable?
    private(set) var isRunning = false
    var meteringClients = 0
    var meteringTask: Task<Void, Never>?

    init(
        settingsStore: DisplayPilotSettingsStore,
        router: AudioRouter = .shared,
        monitor: AudioProcessMonitor = AudioProcessMonitor(),
        featureAccess: @escaping () -> Bool = { true }
    ) {
        self.settingsStore = settingsStore
        self.router = router
        self.monitor = monitor
        self.featureAccess = featureAccess
        settings = settingsStore.settings.appVolume
    }

    /// The feature is switched on (Funktionsbaukasten) and licensed.
    var isAvailable: Bool { featureAccess() }
    var isEnabledByUser: Bool {
        settingsStore.settings.featureOverridesByID[DisplayPilotFeatureID.appVolume.rawValue] ?? true
    }

    /// Apps playing right now, then remembered apps that are silent.
    var playingEntries: [AppVolumeEntry] {
        sources.filter(\.isPlaying).map(entry(for:))
    }

    /// Audio clients that can be adjusted before their next playback starts.
    var otherSilentEntries: [AppVolumeEntry] {
        sources.filter { !$0.isPlaying && settings.byBundleIdentifier[$0.bundleIdentifier] == nil }
            .map(entry(for:))
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    var rememberedSilentEntries: [AppVolumeEntry] {
        let playing = Set(playingEntries.map(\.bundleIdentifier))
        let running = Set(sources.map(\.bundleIdentifier))
        return settings.byBundleIdentifier
            .filter { !playing.contains($0.key) }
            .map { bundle, setting in
                makeEntry(bundle, name: setting.name, isRunning: running.contains(bundle), isPlaying: false)
            }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    func start() {
        guard !isRunning else { return }
        isRunning = true
        router.onStateChange = { [weak self] in self?.routerDidChange() }
        refreshOutputDevices()
        monitor.onChange = { [weak self] apps in
            self?.sources = apps
            self?.reconcile()
        }
        // Imports, scenes and the feature switch all arrive as settings changes.
        settingsObserver = settingsStore.$settings
            .map { ($0.appVolume, $0.featureOverridesByID[DisplayPilotFeatureID.appVolume.rawValue]) }
            .removeDuplicates { $0 == $1 }
            .sink { [weak self] value, _ in
                guard let self else { return }
                if value != settings { settings = value }
                objectWillChange.send()
                reconcile()
            }
        monitor.start()
    }

    func stop() {
        guard isRunning else { return }
        isRunning = false
        Self.keyRoutingActive.set(false)
        monitor.stop()
        monitor.onChange = nil
        router.onStateChange = nil
        settingsObserver = nil
        sources = []
        Task { await router.setApps([]) }
    }

    func level(for bundleIdentifier: String) -> Double {
        settings.byBundleIdentifier[bundleIdentifier]?.level ?? 1
    }

    func isMuted(_ bundleIdentifier: String) -> Bool {
        settings.byBundleIdentifier[bundleIdentifier]?.isMuted ?? false
    }

    func setLevel(_ level: Double, for bundleIdentifier: String, name: String) {
        update(bundleIdentifier, name: name) {
            $0.level = level
            if level > 0.005 { $0.isMuted = false }
        }
    }

    func toggleMute(_ bundleIdentifier: String, name: String) {
        update(bundleIdentifier, name: name) { $0.isMuted.toggle() }
    }

    /// Back to 100 % and unmuted; the chosen output device stays.
    func reset(_ bundleIdentifier: String) {
        var next = settings
        next.byBundleIdentifier[bundleIdentifier]?.level = 1
        next.byBundleIdentifier[bundleIdentifier]?.isMuted = false
        apply(next)
    }

    func setAllowsBoost(_ allows: Bool) {
        var next = settings
        next.allowsBoost = allows
        apply(next)
    }

    func setShowsMenuBarItem(_ shows: Bool) {
        var next = settings
        next.showsMenuBarItem = shows
        apply(next)
    }

    func setEnabled(_ isEnabled: Bool) {
        settingsStore.setFeatureOverride(isEnabled, for: .appVolume)
    }

    /// Changes the frontmost app's level by `delta`; returns its new state for
    /// the on-screen hint, or nil when no regular app is frontmost.
    @discardableResult
    func adjustFrontmostApp(by delta: Double?) -> AppVolumeEntry? {
        guard isAvailable,
              let app = NSWorkspace.shared.frontmostApplication,
              let bundle = app.bundleIdentifier,
              bundle != Bundle.main.bundleIdentifier
        else { return nil }
        let name = app.localizedName ?? bundle
        if let delta {
            setLevel(min(max(level(for: bundle) + delta, 0), settings.maximumLevel), for: bundle, name: name)
        } else {
            toggleMute(bundle, name: name)
        }
        let source = sources.first { $0.bundleIdentifier == bundle }
        return makeEntry(bundle, name: name, isRunning: true, isPlaying: source?.isPlaying ?? false)
    }

    func update(_ bundleIdentifier: String, name: String, change: (inout AppVolumeSetting) -> Void) {
        var next = settings
        var setting = next.byBundleIdentifier[bundleIdentifier] ?? AppVolumeSetting(name: name)
        setting.name = name
        change(&setting)
        next.byBundleIdentifier[bundleIdentifier] = setting
        apply(next)
    }

    func applyingReplacement(_ next: AppVolumeSettings) { apply(next) }

    private func apply(_ next: AppVolumeSettings) {
        let normalized = next.normalized()
        guard normalized != settings else { return }
        settings = normalized
        settingsStore.setAppVolumeSettings(normalized)
        reconcile()
    }

    private func entry(for source: AudioSourceApp) -> AppVolumeEntry {
        makeEntry(source.bundleIdentifier, name: source.name, isRunning: true, isPlaying: source.isPlaying)
    }

    private func makeEntry(_ bundleIdentifier: String, name: String, isRunning: Bool, isPlaying: Bool) -> AppVolumeEntry {
        let setting = settings.byBundleIdentifier[bundleIdentifier]
        return AppVolumeEntry(
            bundleIdentifier: bundleIdentifier, name: name, isRunning: isRunning, isPlaying: isPlaying,
            level: level(for: bundleIdentifier), isMuted: isMuted(bundleIdentifier),
            isUnavailable: unavailableBundleIdentifiers.contains(bundleIdentifier),
            outputDeviceUID: setting?.outputDeviceUID, outputDeviceName: setting?.outputDeviceName
        )
    }

    /// Only changed, running apps get a tap; everything else stays native.
    func reconcile() {
        Self.keyRoutingActive.set(isRunning && isAvailable)
        let plans = isRunning && isAvailable ? Self.plans(for: sources, settings: settings) : []
        Task { [router] in
            await router.setApps(plans)
            routerDidChange()
        }
    }
}
