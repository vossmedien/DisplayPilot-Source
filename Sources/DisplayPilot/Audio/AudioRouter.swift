import AppKit
import CoreAudio
import Foundation

/// Owns DisplayPilot's single audio engine and decides its topology from two
/// inputs: the multi-output plan (several devices, delays, a global tap) and
/// the apps that have their own level or output. Without either, nothing runs. Engine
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
        /// Chosen output device; nil follows the macOS output.
        var outputUID: String? = nil
        /// False for apps that only have their own output (100 %, not muted).
        var adjustsLevel = true
    }

    enum Mode: Equatable, Sendable {
        case stopped
        /// Changed apps play on their device; others stay native.
        case apps
        case multiOutput
    }

    static let shared = AudioRouter()
    nonisolated static let globalSourceID = "global"

    let engine = SynchronizedAudioOutputEngine()
    let worker = DispatchQueue(label: "de.vossmedien.DisplayPilot.audio-router", qos: .userInitiated)
    private(set) var multiOutput: MultiOutputPlan?
    private(set) var apps: [AppPlan] = []
    private(set) var mode: Mode = .stopped
    private(set) var failedSourceIDs: Set<String> = []
    /// Chosen or system devices that could not start for the apps.
    private(set) var failedDeviceUIDs: Set<String> = []
    var appliedSinkKey: String?
    private var multiOutputMasterGain: Float = 1
    private var tail: Task<Void, Never>?
    var systemObserver: AudioObjectPropertyListenerBlock?
    var hardwareState: HardwareState?
    var rateObservers: [AudioObjectID: AudioObjectPropertyListenerBlock] = [:]
    var wakeObserver: NSObjectProtocol?
    var settleTask: Task<Void, Never>?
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

    nonisolated static func appSourceID(_ bundleIdentifier: String) -> String { "app:\(bundleIdentifier)" }

    // MARK: - Topology

    func reconcile() async throws -> [String] {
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
        guard let multiOutput else {
            await applyApps()
            return []
        }
        let outputs = multiOutput.outputs
        let clockUID = multiOutput.clockDeviceUID
        let sinkKey = "\(clockUID)|" + outputs.map(\.uid).joined(separator: ",")
        let routes = AudioTopology.plan(multiOutput: multiOutput, apps: apps, connected: [], defaultUID: nil).routes
        let excluded = routes.flatMap(\.app.processes)
        let sources = [.init(id: Self.globalSourceID, kind: .global(excluding: excluded), gain: 1)]
            + routes.map(Self.spec(for:))
        let restarts = sinkKey != appliedSinkKey
        let engine = self.engine
        engine.masterGain = multiOutputMasterGain

        let result: Result<(failedDevices: [String], failedSources: [String]), Error> = await run {
            do {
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
            "Audio router mode=multiOutput restarted=\(restarts, privacy: .public) sources=\(sources.count, privacy: .public) apps=\(self.apps.map(\.bundleIdentifier).joined(separator: ","), privacy: .public)"
        )
        switch result {
        case .success(let failures):
            appliedSinkKey = sinkKey
            finish(mode: .multiOutput, failedSources: failures.failedSources, failedDevices: [])
            logFailures(devices: failures.failedDevices.count, sources: failures.failedSources)
            observeHardware(sinkDeviceIDs: [])
            return failures.failedDevices
        case .failure(let error):
            let failure = error as NSError
            DisplayPilotLog.audio.error(
                "Audio router start failed domain=\(failure.domain, privacy: .public) code=\(failure.code, privacy: .public)"
            )
            appliedSinkKey = nil
            mode = .stopped
            observeHardware(sinkDeviceIDs: [])
            onStateChange?()
            throw error
        }
    }

    nonisolated static func spec(for route: AudioTopology.Route) -> SynchronizedAudioOutputEngine.SourceSpec {
        .init(
            id: appSourceID(route.app.bundleIdentifier), kind: .app(processes: route.app.processes),
            gain: route.app.gain, sinkUID: route.sinkUID
        )
    }

    func finish(mode: Mode, failedSources: [String], failedDevices: Set<String>) {
        self.mode = mode
        failedSourceIDs = Set(failedSources)
        failedDeviceUIDs = failedDevices
        scheduleRetryIfNeeded()
        onStateChange?()
    }

    func logFailures(devices: Int, sources: [String]) {
        guard devices > 0 || !sources.isEmpty else { return }
        DisplayPilotLog.audio.error(
            "Audio router failures devices=\(devices, privacy: .public) sources=\(sources.joined(separator: ","), privacy: .public)"
        )
    }

    /// A tap can fail right after a device change while the HAL re-routes the
    /// app; retry a few times instead of leaving the app at its native level.
    private func scheduleRetryIfNeeded() {
        guard !failedSourceIDs.isEmpty || !failedDeviceUIDs.isEmpty else {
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

    func run<Value: Sendable>(_ work: @escaping @Sendable () -> Value) async -> Value {
        await withCheckedContinuation { continuation in
            worker.async { continuation.resume(returning: work()) }
        }
    }
}
