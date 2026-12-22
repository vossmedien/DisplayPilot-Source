import CoreAudio
import Foundation

/// Owns DisplayPilot's single audio engine and decides its topology from two
/// inputs: the multi-output plan (several devices, delays, a global tap) and
/// the apps that have their own level. Without either, nothing runs. Engine
/// calls block on the HAL, so they run on one serial worker queue in order.
@MainActor
final class AudioRouter {
    struct MultiOutputPlan: Equatable, Sendable {
        var outputs: [SynchronizedAudioOutputEngine.Output]
        var clockDeviceUID: String
    }

    struct AppPlan: Equatable, Sendable {
        let bundleIdentifier: String
        var processes: [AudioObjectID]
        var gain: Float
    }

    enum Mode: Equatable, Sendable {
        case stopped
        /// Adjusted apps play on the current macOS output; others stay native.
        case appLevels(outputUID: String)
        case multiOutput
    }

    static let shared = AudioRouter()
    static let globalSourceID = "global"

    let engine = SynchronizedAudioOutputEngine()
    private let worker = DispatchQueue(label: "de.vossmedien.DisplayPilot.audio-router", qos: .userInitiated)
    private(set) var multiOutput: MultiOutputPlan?
    private(set) var apps: [AppPlan] = []
    private(set) var mode: Mode = .stopped
    private(set) var failedSourceIDs: Set<String> = []
    private var appliedSinkKey: String?
    private var multiOutputMasterGain: Float = 1
    private var tail: Task<Void, Never>?
    private var defaultOutputObserver: AudioObjectPropertyListenerBlock?
    private var retryTask: Task<Void, Never>?
    private var retryAttempts = 0
    var onStateChange: (() -> Void)?

    /// Starts or retunes playing on several devices. Returns the devices that
    /// could not play. `forceRestart` rebuilds all devices (link recovery).
    func startMultiOutput(_ plan: MultiOutputPlan, forceRestart: Bool = false) async throws -> [String] {
        multiOutput = plan
        if forceRestart { appliedSinkKey = nil }
        return try await reconcile()
    }

    func stopMultiOutput() async {
        multiOutput = nil
        _ = try? await reconcile()
    }

    func setApps(_ plans: [AppPlan]) async {
        guard plans != apps else { return }
        apps = plans
        _ = try? await reconcile()
    }

    /// Live delay/gain/role of one device while playing together.
    func updateOutput(_ output: SynchronizedAudioOutputEngine.Output) {
        guard let index = multiOutput?.outputs.firstIndex(where: { $0.uid == output.uid }) else { return }
        multiOutput?.outputs[index] = output
        let engine = self.engine
        worker.async { engine.update(output) }
    }

    func setMultiOutputMasterGain(_ gain: Float) {
        multiOutputMasterGain = gain
        if mode == .multiOutput { engine.masterGain = gain }
    }

    func injectTestTone(uid: String, tailSeconds: Double) async -> UInt64? {
        let engine = self.engine
        let index = await run { engine.testToneIndex(forSinkUID: uid) }
        guard let index else { return nil }
        return await engine.testTone.play(onSinkAt: index, tailSeconds: tailSeconds)
    }

    func takeSourcePeaks() async -> [String: Float] {
        let engine = self.engine
        return await run { engine.takeSourcePeaks() }
    }

    static func appSourceID(_ bundleIdentifier: String) -> String { "app:\(bundleIdentifier)" }

    // MARK: - Topology

    private func reconcile() async throws -> [String] {
        let previous = tail
        let operation = Task { @MainActor [weak self] () throws -> [String] in
            await previous?.value
            guard let self else { return [] }
            return try await applyDesiredTopology()
        }
        tail = Task { _ = try? await operation.value }
        return try await operation.value
    }

    private func applyDesiredTopology() async throws -> [String] {
        let desiredMode: Mode
        let outputs: [SynchronizedAudioOutputEngine.Output]
        let clockUID: String
        if let multiOutput {
            desiredMode = .multiOutput
            outputs = multiOutput.outputs
            clockUID = multiOutput.clockDeviceUID
        } else if !apps.isEmpty, let defaultUID = MultiOutputAudioService.defaultOutputUID() {
            desiredMode = .appLevels(outputUID: defaultUID)
            outputs = [.init(uid: defaultUID, delayMilliseconds: 0, gain: 1)]
            clockUID = defaultUID
        } else {
            desiredMode = .stopped
            outputs = []
            clockUID = ""
        }
        let sinkKey = desiredMode == .stopped ? nil : "\(desiredMode)|\(clockUID)|" + outputs.map(\.uid).joined(separator: ",")
        let sources = sourceSpecs(for: desiredMode)
        let restarts = sinkKey != appliedSinkKey
        let engine = self.engine
        engine.masterGain = desiredMode == .multiOutput ? multiOutputMasterGain : 1

        let result: Result<(failedDevices: [String], failedSources: [String]), Error> = await run {
            do {
                guard sinkKey != nil else {
                    engine.stop()
                    return .success(([], []))
                }
                var failedDevices: [String] = []
                if restarts {
                    failedDevices = try engine.start(outputs: outputs, clockDeviceUID: clockUID)
                } else {
                    outputs.forEach(engine.update)
                }
                return .success((failedDevices, engine.setSources(sources)))
            } catch {
                engine.stop()
                return .failure(error)
            }
        }
        DisplayPilotLog.audio.info(
            "Audio router mode=\(String(describing: desiredMode), privacy: .public) restarted=\(restarts, privacy: .public) sources=\(sources.count, privacy: .public) apps=\(self.apps.map(\.bundleIdentifier).joined(separator: ","), privacy: .public)"
        )
        switch result {
        case .success(let failures):
            if !failures.failedDevices.isEmpty || !failures.failedSources.isEmpty {
                DisplayPilotLog.audio.error(
                    "Audio router failures devices=\(failures.failedDevices.count, privacy: .public) sources=\(failures.failedSources.joined(separator: ","), privacy: .public)"
                )
            }
            appliedSinkKey = sinkKey
            mode = desiredMode
            failedSourceIDs = Set(failures.failedSources)
            scheduleRetryIfNeeded()
            observeDefaultOutput(desiredMode != .stopped && desiredMode != .multiOutput)
            onStateChange?()
            return failures.failedDevices
        case .failure(let error):
            let failure = error as NSError
            DisplayPilotLog.audio.error(
                "Audio router start failed domain=\(failure.domain, privacy: .public) code=\(failure.code, privacy: .public)"
            )
            appliedSinkKey = nil
            mode = .stopped
            observeDefaultOutput(false)
            onStateChange?()
            throw error
        }
    }

    /// A tap can fail right after a device change while the HAL re-routes the
    /// app; retry a few times instead of leaving the app at its native level.
    private func scheduleRetryIfNeeded() {
        guard !failedSourceIDs.isEmpty else {
            retryAttempts = 0
            return
        }
        guard retryAttempts < 5, retryTask == nil else { return }
        retryAttempts += 1
        retryTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(500))
            guard let self, !Task.isCancelled else { return }
            retryTask = nil
            _ = try? await reconcile()
        }
    }

    private func sourceSpecs(for mode: Mode) -> [SynchronizedAudioOutputEngine.SourceSpec] {
        let appSpecs = apps.map {
            SynchronizedAudioOutputEngine.SourceSpec(id: Self.appSourceID($0.bundleIdentifier), kind: .app(processes: $0.processes), gain: $0.gain)
        }
        switch mode {
        case .stopped: return []
        case .appLevels: return appSpecs
        case .multiOutput:
            let excluded = apps.flatMap(\.processes)
            return [.init(id: Self.globalSourceID, kind: .global(excluding: excluded), gain: 1)] + appSpecs
        }
    }

    /// While adjusted apps play on the macOS output, follow it when it changes.
    private func observeDefaultOutput(_ observes: Bool) {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        let system = AudioObjectID(kAudioObjectSystemObject)
        if observes, defaultOutputObserver == nil {
            let listener: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
                Task { @MainActor [weak self] in _ = try? await self?.reconcile() }
            }
            if AudioObjectAddPropertyListenerBlock(system, &address, .main, listener) == noErr {
                defaultOutputObserver = listener
            }
        } else if !observes, let observer = defaultOutputObserver {
            AudioObjectRemovePropertyListenerBlock(system, &address, .main, observer)
            defaultOutputObserver = nil
        }
    }

    private func run<Value: Sendable>(_ work: @escaping @Sendable () -> Value) async -> Value {
        await withCheckedContinuation { continuation in
            worker.async { continuation.resume(returning: work()) }
        }
    }
}
