import Combine
import CoreAudio
import Foundation
import Synchronization

/// Plays the system audio through several connected outputs at once (e.g.
/// internal speakers, monitors, Bluetooth speaker) with a real delay and volume per
/// device. The macOS default output stays untouched.
@MainActor
final class MultiOutputAudioStore: ObservableObject {
    /// Read by the media-key tap off the main actor.
    final class ActiveFlag: Sendable {
        private let value = Atomic<Bool>(false)
        var isSet: Bool { value.load(ordering: .relaxed) }
        func set(_ isActive: Bool) { value.store(isActive, ordering: .relaxed) }
    }

    /// One app-wide instance: the key tap, popover and settings share its state.
    static let shared = MultiOutputAudioStore()
    nonisolated static let engineActive = ActiveFlag()
    static let defaultsKey = "displayPilot.audio.multiOutput.v1"
    static let trimRange: ClosedRange<Double> = -300...300

    @Published private(set) var devices: [AudioOutputDevice] = []
    @Published private(set) var state: PersistedState
    @Published private(set) var isActive = false
    @Published private(set) var isWorking = false
    @Published var isCalibrating = false
    @Published var lastError: String?
    @Published var lastMessage: String?

    private let defaults: UserDefaults
    var router: AudioRouter { AudioRouter.shared }
    let calibrator = AudioLatencyCalibrator()
    var calibrationTask: Task<Void, Never>?
    var deviceChangeListener: AudioObjectPropertyListenerBlock?
    var deviceRefreshTask: Task<Void, Never>?
    /// Set at launch: TVs whose own volume DisplayPilot controls (webOS).
    weak var externalOutputVolume: (any ExternalOutputVolumeControlling)?

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        state = defaults.data(forKey: Self.defaultsKey)
            .flatMap { try? JSONDecoder().decode(PersistedState.self, from: $0) } ?? PersistedState()
    }

    var selectedConnectedDevices: [AudioOutputDevice] {
        state.selectedUIDs.compactMap { uid in devices.first { $0.uid == uid } }
    }

    var canActivate: Bool {
        selectedConnectedDevices.count >= 2 && !isWorking && !isCalibrating
    }

    func refresh() {
        observeDeviceChanges()
        let legacyDefault = state.previousDefaultOutputUID
        Task {
            let devices = await Task.detached(priority: .userInitiated) {
                MultiOutputAudioService.removeLegacyDevice(restoringDefault: legacyDefault)
                return MultiOutputAudioService.connectedOutputDevices()
            }.value
            self.devices = devices
            if legacyDefault != nil { updateState { $0.previousDefaultOutputUID = nil } }
        }
    }

    func setSelected(_ isSelected: Bool, uid: String) {
        var selected = state.selectedUIDs.filter { $0 != uid }
        if isSelected { selected.append(uid) }
        updateState { $0.selectedUIDs = selected }
    }

    /// Effective extra delay per device: automatic alignment plus manual trim.
    /// A negative trim makes a device sound earlier, i.e. delays all others.
    func compensationMilliseconds(for uid: String) -> Double {
        let latencies = Dictionary(uniqueKeysWithValues: selectedConnectedDevices.map { device in
            (device.uid, state.latencyMillisecondsByUID[device.uid] ?? device.reportedLatencyMilliseconds)
        })
        return AudioLatencyAlignment.compensation(
            forMeasuredLatencies: latencies, trims: state.trimMillisecondsByUID
        )[uid] ?? 0
    }

    func gain(for uid: String) -> Double {
        state.gainByUID[uid] ?? 1
    }

    func setTrim(_ milliseconds: Double, uid: String) {
        updateState { $0.trimMillisecondsByUID[uid] = min(max(milliseconds, Self.trimRange.lowerBound), Self.trimRange.upperBound) }
        applyOutputs()
    }

    func setGain(_ gain: Double, uid: String) {
        updateState { $0.gainByUID[uid] = min(max(gain, 0), 1) }
        applyOutputs()
    }

    func activate() {
        guard canActivate, !isWorking else {
            if !canActivate { lastError = MultiOutputAudioError.tooFewDevices.errorDescription }
            return
        }
        Task { await startPlayback() }
    }

    /// Starts playing on the selected devices; true once they play.
    @discardableResult
    func startPlayback() async -> Bool {
        guard selectedConnectedDevices.count >= 2, !isWorking, !isActive else { return isActive }
        let selected = selectedConnectedDevices
        let outputs = selected.map(output(for:))
        // The built-in output has the steadiest clock, so it drives capture when selected.
        let plan = AudioRouter.MultiOutputPlan(
            outputs: outputs,
            clockDeviceUID: (selected.first(where: \.isBuiltIn) ?? selected[0]).uid
        )
        applyMasterGain()
        // A restore left over from an interrupted session must win over the
        // volumes that session itself raised to 100 %.
        let savedVolumes = state.previousHardwareVolumeByUID
        let uids = outputs.map(\.uid)
        isWorking = true
        lastError = nil
        defer { isWorking = false }
        let prepared = await Task.detached(priority: .userInitiated) {
            let unmuted = MultiOutputAudioService.setMuted(false, uids: uids)
            let raised = Self.equalizeHardwareVolumes(uids: uids)
            return (unmuted: unmuted, volumes: raised.merging(savedVolumes) { _, saved in saved })
        }.value
        do {
            var failed = try await router.startMultiOutput(plan)
            var renegotiated = false
            // A stuck HDMI/DisplayPort audio channel recovers after renegotiating the link.
            let stuckDisplays = DisplayAudioLinkRecovery.displayIDs(forAudioUIDs: failed)
            if !stuckDisplays.isEmpty {
                await Task.detached(priority: .userInitiated) {
                    DisplayAudioLinkRecovery.renegotiate(stuckDisplays)
                }.value
                failed = try await router.startMultiOutput(plan, forceRestart: true)
                renegotiated = true
            }
            updateState {
                $0.unmutedUIDs = Array(Set($0.unmutedUIDs + prepared.unmuted))
                $0.previousHardwareVolumeByUID = prepared.volumes
            }
            setActive(true)
            let playing = selected.filter { !failed.contains($0.uid) }
            lastMessage = [
                L10n.format("audio.multiOutput.active", "Ton läuft über %@.", playing.map(\.name).joined(separator: ", ")),
                renegotiated
                    ? L10n.string("audio.multiOutput.renegotiated", "Hängender Monitor-Tonkanal wurde neu verbunden (Bild flackerte kurz).")
                    : nil,
                unavailableNote(failed, among: selected)
            ].compactMap { $0 }.joined(separator: " ")
            return true
        } catch {
            await router.stopMultiOutput()
            await Task.detached(priority: .userInitiated) {
                MultiOutputAudioService.setMuted(true, uids: prepared.unmuted)
                Self.restoreHardwareVolumes(prepared.volumes)
            }.value
            await restoreExternalVolumes()
            lastError = error.localizedDescription
            return false
        }
    }

    func deactivate() {
        guard !isWorking else { return }
        let calibration = calibrationTask
        calibration?.cancel()
        let unmuted = state.unmutedUIDs
        let volumes = state.previousHardwareVolumeByUID
        isWorking = true
        lastError = nil
        Task {
            // A running calibration may still write the TV; restore after it stopped.
            await calibration?.value
            await router.stopMultiOutput()
            await Task.detached(priority: .userInitiated) {
                MultiOutputAudioService.setMuted(true, uids: unmuted)
                Self.restoreHardwareVolumes(volumes)
            }.value
            await restoreExternalVolumes()
            updateState {
                $0.unmutedUIDs = []
                $0.previousHardwareVolumeByUID = [:]
            }
            setActive(false)
            lastMessage = L10n.string("audio.multiOutput.inactive", "Mehrfachausgabe beendet, normale Ausgabe aktiv.")
            isWorking = false
        }
    }

    /// Volume keys steer the shared level of all devices while playing together.
    func handleVolumeKey(_ command: VolumeKeyCommand) {
        switch command {
        case .mute:
            updateState { $0.isMasterMuted.toggle() }
        case .up, .down:
            let level = min(max(state.masterGain + (command.delta ?? 0), 0), 1)
            updateState {
                $0.masterGain = level
                $0.isMasterMuted = false
            }
        }
        applyMasterGain()
    }

    private func output(for device: AudioOutputDevice) -> SynchronizedAudioOutputEngine.Output {
        .init(
            uid: device.uid,
            delayMilliseconds: compensationMilliseconds(for: device.uid),
            gain: Float(gain(for: device.uid)),
            channelRole: channelRole(for: device.uid)
        )
    }

    func applyOutputs() {
        guard isActive else { return }
        for device in selectedConnectedDevices { router.updateOutput(output(for: device)) }
    }

    private func setActive(_ active: Bool) {
        isActive = active
        Self.engineActive.set(active)
    }

    func updateState(_ change: (inout PersistedState) -> Void) {
        var next = state
        change(&next)
        guard next != state else { return }
        state = next
        if let data = try? JSONEncoder().encode(next) { defaults.set(data, forKey: Self.defaultsKey) }
    }
}
