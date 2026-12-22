import CoreAudio
import Foundation

extension AudioRouter {
    /// Without playing on several devices: opens and closes only what changed,
    /// so one app moving to another device does not interrupt the others.
    func applyApps() async {
        let engine = self.engine
        let apps = self.apps
        let leavesMultiOutput = appliedSinkKey != nil || mode == .multiOutput
        appliedSinkKey = nil
        engine.masterGain = 1
        let applied = await run {
            if leavesMultiOutput || apps.isEmpty { engine.stop() }
            guard !apps.isEmpty else { return (AppliedApps(), [AudioObjectID]()) }
            let applied = Self.applyAppTopology(
                engine: engine, apps: apps,
                connected: MultiOutputAudioService.connectedOutputDevices(),
                defaultUID: MultiOutputAudioService.defaultOutputUID()
            )
            return (applied, engine.sinks.map(\.deviceID))
        }
        DisplayPilotLog.audio.info(
            "Audio router mode=\(String(describing: applied.0.mode), privacy: .public) devices=\(applied.1.count, privacy: .public) apps=\(apps.map(\.bundleIdentifier).joined(separator: ","), privacy: .public)"
        )
        finish(mode: applied.0.mode, failedSources: applied.0.failedSources, failedDevices: applied.0.failedDevices)
        logFailures(devices: applied.0.failedDevices.count, sources: applied.0.failedSources)
        observeHardware(sinkDeviceIDs: applied.1)
    }

    struct AppliedApps: Sendable {
        var mode: Mode = .stopped
        var failedSources: [String] = []
        var failedDevices: Set<String> = []
    }

    /// A device that cannot start counts as missing and the plan is made again,
    /// so its apps move to the system output or stay untouched, never silent.
    nonisolated static func applyAppTopology(
        engine: some AppAudioEngine, apps: [AppPlan], connected: [AudioOutputDevice], defaultUID: String?
    ) -> AppliedApps {
        var result = AppliedApps()
        while true {
            let plan = AudioTopology.plan(
                multiOutput: nil, apps: apps, connected: connected, defaultUID: defaultUID,
                failedDeviceUIDs: result.failedDevices
            )
            guard plan.mode != .stopped else {
                engine.stop()
                return result
            }
            let failed = Set(engine.openOutputs(plan.outputs, clockDeviceUID: plan.clockDeviceUID))
            // Every pass must exclude a new device, so the loop ends.
            if !failed.subtracting(result.failedDevices).isEmpty {
                result.failedDevices.formUnion(failed)
                continue
            }
            result.failedSources = engine.setSources(plan.routes.map(spec(for:)))
            engine.closeOutputs(keeping: Set(plan.outputs.map(\.uid)))
            result.mode = plan.mode
            return result
        }
    }
}
