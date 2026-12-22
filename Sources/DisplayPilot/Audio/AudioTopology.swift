import Foundation

/// The pure part of the `AudioRouter`: which devices to open and which app
/// plays on which of them.
enum AudioTopology {
    typealias Output = SynchronizedAudioOutputEngine.Output

    struct Route: Equatable, Sendable {
        let app: AudioRouter.AppPlan
        /// nil: every open device (playing on several devices).
        let sinkUID: String?
    }

    struct Plan: Equatable, Sendable {
        var mode: AudioRouter.Mode
        var outputs: [Output]
        var clockDeviceUID: String
        var routes: [Route]

        static let stopped = Plan(mode: .stopped, outputs: [], clockDeviceUID: "", routes: [])
    }

    /// Playing on several devices wins: own outputs pause and only apps with
    /// their own level leave the shared mix. Otherwise each app plays on its
    /// chosen device; without that device it follows the macOS output, and if
    /// there is nothing to change it is not tapped at all.
    static func plan(
        multiOutput: AudioRouter.MultiOutputPlan?,
        apps: [AudioRouter.AppPlan],
        connected: [AudioOutputDevice],
        defaultUID: String?,
        failedDeviceUIDs: Set<String> = []
    ) -> Plan {
        if let multiOutput {
            return Plan(
                mode: .multiOutput, outputs: multiOutput.outputs, clockDeviceUID: multiOutput.clockDeviceUID,
                routes: apps.filter(\.adjustsLevel).map { Route(app: $0, sinkUID: nil) }
            )
        }
        let usable = Set(connected.map(\.uid)).subtracting(failedDeviceUIDs)
        let systemUID = defaultUID.flatMap { failedDeviceUIDs.contains($0) ? nil : $0 }
        let routes: [Route] = apps.compactMap { app in
            if let chosen = app.outputUID, usable.contains(chosen) { return Route(app: app, sinkUID: chosen) }
            guard app.adjustsLevel, let systemUID else { return nil }
            return Route(app: app, sinkUID: systemUID)
        }
        guard !routes.isEmpty else { return .stopped }
        var uids: [String] = []
        for uid in routes.compactMap(\.sinkUID) where !uids.contains(uid) { uids.append(uid) }
        // The built-in output neither disappears nor drifts much, so unplugging
        // a chosen device never takes the capture clock with it.
        let clockUID = connected.first(where: \.isBuiltIn)?.uid ?? defaultUID ?? uids[0]
        return Plan(
            mode: .apps,
            outputs: uids.map { Output(uid: $0, delayMilliseconds: 0, gain: 1) },
            clockDeviceUID: clockUID,
            routes: routes
        )
    }
}

/// The engine calls that change which apps play where without restarting.
protocol AppAudioEngine: AnyObject {
    /// Opens missing or outdated devices, leaving running ones alone; returns
    /// the devices that could not start.
    func openOutputs(_ outputs: [SynchronizedAudioOutputEngine.Output], clockDeviceUID: String) -> [String]
    /// Returns the ids of sources that could not start. Those are not tapped.
    func setSources(_ specs: [SynchronizedAudioOutputEngine.SourceSpec]) -> [String]
    func closeOutputs(keeping uids: Set<String>)
    func stop()
}

extension SynchronizedAudioOutputEngine: AppAudioEngine {}

/// Matches running sources to the wanted ones.
enum AudioSourceReconciler {
    /// A source that has to be rebuilt is replaced make-before-break, so the
    /// app is not heard unprocessed in between. If the replacement fails, the
    /// old source is stopped as well: a tap without a valid way to a device
    /// would keep the app silent.
    static func apply<Source>(
        _ specs: [SynchronizedAudioOutputEngine.SourceSpec],
        to sources: inout [String: Source],
        isCurrent: (Source, SynchronizedAudioOutputEngine.SourceSpec) -> Bool,
        retune: (Source, SynchronizedAudioOutputEngine.SourceSpec) -> Void,
        make: (SynchronizedAudioOutputEngine.SourceSpec) throws -> Source,
        stop: (Source) -> Void
    ) -> [String] {
        let wanted = Set(specs.map(\.id))
        for (id, source) in sources where !wanted.contains(id) {
            stop(source)
            sources.removeValue(forKey: id)
        }
        var failed: [String] = []
        for spec in specs {
            let existing = sources[spec.id]
            if let existing, isCurrent(existing, spec) {
                retune(existing, spec)
                continue
            }
            let replacement = try? make(spec)
            if let existing { stop(existing) }
            sources[spec.id] = replacement
            if replacement == nil { failed.append(spec.id) }
        }
        return failed
    }
}
