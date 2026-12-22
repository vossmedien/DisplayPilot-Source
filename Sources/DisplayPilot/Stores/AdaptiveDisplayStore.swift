import AppKit
import Combine
import Foundation

@MainActor
final class AdaptiveDisplayStore: ObservableObject {
    @Published var settings: AdaptiveDisplaySettings
    @Published var decisions: [AdaptiveDisplayDecision] = []
    @Published var ambientAvailability: AmbientLightAvailability
    @Published var lastMessage: String?
    @Published private(set) var lastError: String?
    @Published private(set) var isApplying = false

    private let settingsStore: DisplayPilotSettingsStore
    let dimmingStore: DimmingStore
    private let hardwareStore: DisplayHardwareStore
    let ambientProvider: any AmbientLightReadingProviding
    private var monitorTask: Task<Void, Never>?
    private var transitionTask: Task<Void, Never>?
    var lastAppliedContext: (value: Double, source: String)?
    private var cancellables = Set<AnyCancellable>()
    var frontmostBundleIdentifier: String?
    var activeWorkspaceID: String?

    init(
        settingsStore: DisplayPilotSettingsStore,
        dimmingStore: DimmingStore,
        hardwareStore: DisplayHardwareStore,
        ambientProvider: any AmbientLightReadingProviding = PublicAmbientLightSensorProvider()
    ) {
        self.settingsStore = settingsStore
        self.dimmingStore = dimmingStore
        self.hardwareStore = hardwareStore
        self.ambientProvider = ambientProvider
        settings = settingsStore.settings.adaptiveDisplay
        ambientAvailability = .unavailable(L10n.string("adaptive.sensor.notChecked", "Sensor noch nicht geprüft."))
        observeSettings()
        dimmingStore.onManualBrightnessChanged = { [weak self] value, display in
            self?.learnManualCorrectionIfEnabled(value, for: display)
        }
    }

    deinit {
        monitorTask?.cancel()
        transitionTask?.cancel()
    }

    func start() {
        frontmostBundleIdentifier = NSWorkspace.shared.frontmostApplication?.bundleIdentifier
        restartMonitor()
        if settings.isEnabled { applyNow(reason: .synchronizedBrightness) }
    }

    func stop() {
        monitorTask?.cancel()
        transitionTask?.cancel()
        monitorTask = nil
        transitionTask = nil
        isApplying = false
    }

    func setEnabled(_ enabled: Bool) {
        updateSettings { $0.isEnabled = enabled }
        if enabled { applyNow(reason: .synchronizedBrightness) }
    }

    func setPaused(_ paused: Bool) {
        updateSettings { $0.isPaused = paused }
        lastMessage = paused
            ? L10n.string("adaptive.paused", "Adaptive Displays pausiert.")
            : L10n.string("adaptive.resumed", "Adaptive Displays fortgesetzt.")
        if !paused { applyNow(reason: .synchronizedBrightness) }
    }

    func updateSettings(_ update: (inout AdaptiveDisplaySettings) -> Void) {
        settingsStore.updateAdaptiveDisplaySettings(update)
    }

    func userSetBrightness(_ brightness: Double, for display: DimmableDisplay) {
        let selected = min(max(brightness, 0), 1)
        learnManualCorrectionIfEnabled(selected, for: display)
        dimmingStore.setBrightness(selected, for: display.id)
        if display.isBuiltIn, settings.isEnabled, allowsBuiltInBrightnessSync {
            applyNow(reason: .manualCorrection)
        }
    }

    func handleDisplayTopologyChanged() {
        guard settings.isEnabled, !settings.isPaused else { return }
        applyNow(reason: .synchronizedBrightness)
    }

    func handleFrontmostApplication(_ bundleIdentifier: String?) {
        guard frontmostBundleIdentifier != bundleIdentifier else { return }
        frontmostBundleIdentifier = bundleIdentifier
        guard settings.isEnabled, !settings.isPaused else { return }
        if bundleIdentifier.flatMap({ settings.brightnessByBundleIdentifier[$0] }) != nil {
            applyNow(reason: .applicationProfile)
        }
    }

    func handleWorkspaceChanged(_ workspaceID: String?) {
        activeWorkspaceID = workspaceID
        guard settings.isEnabled, !settings.isPaused else { return }
        if workspaceID.flatMap({ settings.brightnessByWorkspaceID[$0] }) != nil {
            applyNow(reason: .workspaceProfile)
        }
    }

    func resumeAfterWake() {
        restartMonitor()
        if settings.isEnabled, !settings.isPaused {
            applyNow(reason: .synchronizedBrightness)
        }
    }

    func suspendForSleep() {
        transitionTask?.cancel()
        monitorTask?.cancel()
        isApplying = false
    }

    func applyNow(reason requestedReason: AdaptiveDisplayReason) {
        transitionTask?.cancel()
        transitionTask = Task { @MainActor [weak self] in
            await self?.applyCurrentContext(requestedReason: requestedReason)
        }
    }

    private func applyCurrentContext(requestedReason: AdaptiveDisplayReason) async {
        guard settings.isEnabled, !settings.isPaused else { return }
        if let until = settings.manualOverrideUntil, until > Date() {
            lastMessage = L10n.string("adaptive.override.active", "Manuelles Überschreiben ist aktiv.")
            return
        }
        if dimmingStore.displays.isEmpty { dimmingStore.refreshDisplays() }
        guard let builtIn = dimmingStore.displays.first(where: \.isBuiltIn) else {
            lastError = L10n.string("adaptive.internalMissing", "Internes Referenzdisplay nicht gefunden.")
            return
        }
        let externalDisplays = dimmingStore.displays.filter { !$0.isBuiltIn }
        guard !externalDisplays.isEmpty else {
            decisions = []
            lastMessage = L10n.string("adaptive.externalMissing", "Nur das interne Display ist verbunden; es wurde nichts verändert.")
            return
        }

        isApplying = true
        defer { isApplying = false }
        lastError = nil
        guard let context = await contextBrightness(builtIn: builtIn, requestedReason: requestedReason) else {
            decisions = []
            lastMessage = L10n.string(
                "adaptive.noActiveSource",
                "Keine adaptive Quelle ist aktiv; die externen Displays bleiben unverändert."
            )
            return
        }
        if isUnchangedPeriodicContext(context, requestedReason: requestedReason) { return }
        var nextDecisions: [AdaptiveDisplayDecision] = []
        for display in externalDisplays {
            guard !Task.isCancelled else { return }
            let key = DisplayHardwareStore.displayKey(for: display)
            let calibration = settings.calibrationsByDisplayKey[key]
                ?? AdaptiveDisplayCalibration(displayKey: key)
            let target = AdaptiveDisplayEngine.mappedBrightness(source: context.value, calibration: calibration)
            let current = dimmingStore.brightness(for: display.id)
            let decision = AdaptiveDisplayDecision(
                displayKey: key,
                displayName: display.name,
                targetBrightness: target,
                reason: context.reason,
                sourceDescription: context.source
            )
            nextDecisions.append(decision)
            guard AdaptiveDisplayEngine.shouldApply(current: current, target: target, hysteresis: settings.hysteresis) else { continue }
            await transition(display: display, from: current, to: target)
            if let error = hardwareStore.brightnessWriteStatus(for: display)?.error {
                lastError = L10n.format("adaptive.ddcFailed", "%@: %@", display.name, error)
            }
        }
        decisions = nextDecisions
        lastAppliedContext = (context.value, context.source)
        if lastError == nil {
            lastMessage = decisionSummary(nextDecisions)
        }
    }

    private func transition(display: DimmableDisplay, from current: Double, to target: Double) async {
        let duration = settings.transitionDuration
        let stepCount = duration == 0 ? 1 : min(max(Int(duration * 5), 2), 20)
        for step in 1...stepCount {
            guard !Task.isCancelled else { return }
            let progress = Double(step) / Double(stepCount)
            let didApply = await dimmingStore.setBrightnessAwaitingHardwareWrite(
                current + (target - current) * progress,
                for: display.id
            )
            guard didApply else { return }
            if step < stepCount { try? await Task.sleep(for: .seconds(duration / Double(stepCount))) }
        }
    }

    private func observeSettings() {
        settingsStore.$settings
            .map(\.adaptiveDisplay)
            .removeDuplicates()
            .sink { [weak self] value in
                guard let self else { return }
                if value.ignoringLearnedCorrections != settings.ignoringLearnedCorrections { lastAppliedContext = nil }
                settings = value
                if !value.isEnabled || value.isPaused {
                    transitionTask?.cancel()
                    transitionTask = nil
                    isApplying = false
                }
                restartMonitor()
            }
            .store(in: &cancellables)
    }

    private func restartMonitor() {
        monitorTask?.cancel()
        monitorTask = nil
        guard settings.isEnabled, !settings.isPaused else { return }
        monitorTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(30))
                guard !Task.isCancelled else { return }
                self?.applyNow(reason: .schedule)
            }
        }
    }

}
