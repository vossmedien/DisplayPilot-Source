import CoreAudio
import Foundation

/// One Core Audio client process as reported by the HAL.
struct AudioClientProcess: Equatable, Sendable {
    let objectID: AudioObjectID
    let processIdentifier: pid_t
    /// The app that macOS holds responsible (e.g. Safari for its WebKit GPU
    /// process, the browser for its renderer helpers).
    let responsibleProcessIdentifier: pid_t
    let isRunningOutput: Bool
    /// Bundle identity recovered from the executable when Launch Services has
    /// no entry for the audio process (e.g. a Chromium helper).
    let resolvedIdentity: AudioAppIdentity?

    init(
        objectID: AudioObjectID,
        processIdentifier: pid_t,
        responsibleProcessIdentifier: pid_t,
        isRunningOutput: Bool,
        resolvedIdentity: AudioAppIdentity? = nil
    ) {
        self.objectID = objectID
        self.processIdentifier = processIdentifier
        self.responsibleProcessIdentifier = responsibleProcessIdentifier
        self.isRunningOutput = isRunningOutput
        self.resolvedIdentity = resolvedIdentity
    }
}

/// The user-facing identity of a responsible app.
struct AudioAppIdentity: Equatable, Sendable {
    let bundleIdentifier: String
    let name: String
    /// Regular (Dock) apps are always listed; other apps only while playing.
    let isRegularApp: Bool
}

/// An app with its helper processes merged, as shown in the mixer.
struct AudioSourceApp: Identifiable, Equatable, Sendable {
    let bundleIdentifier: String
    let name: String
    let processObjectIDs: [AudioObjectID]
    let processIdentifiers: [pid_t]
    let isPlaying: Bool

    var id: String { bundleIdentifier }
}

enum AudioSourceGrouping {
    /// Merges helper processes into their responsible app. Our own process
    /// and processes without an app identity (system daemons) are dropped;
    /// background apps appear only while they output sound.
    static func group(
        _ processes: [AudioClientProcess],
        ownProcessIdentifier: pid_t,
        identity: (pid_t) -> AudioAppIdentity?
    ) -> [AudioSourceApp] {
        let ownBundleIdentifier = identity(ownProcessIdentifier)?.bundleIdentifier
        var order: [String] = []
        var byBundle: [String: (identity: AudioAppIdentity, objects: [AudioObjectID], pids: [pid_t], playing: Bool)] = [:]
        for process in processes {
            let owner = process.responsibleProcessIdentifier > 0
                ? process.responsibleProcessIdentifier
                : process.processIdentifier
            guard owner != ownProcessIdentifier, process.processIdentifier != ownProcessIdentifier else { continue }
            let direct = identity(process.processIdentifier)
            let responsible = identity(owner)
            // A regular app owns its sound even when launched by another app.
            // Helpers use their enclosing app before a generic responsibility host.
            let resolved = process.resolvedIdentity
            let preferred = direct?.isRegularApp == true ? direct : resolved ?? responsible ?? direct
            guard var app = preferred else { continue }
            guard app.bundleIdentifier != ownBundleIdentifier else { continue }
            if responsible?.bundleIdentifier == app.bundleIdentifier, let responsible {
                app = responsible
            }
            if byBundle[app.bundleIdentifier] == nil {
                order.append(app.bundleIdentifier)
                byBundle[app.bundleIdentifier] = (app, [], [], false)
            }
            byBundle[app.bundleIdentifier]?.objects.append(process.objectID)
            byBundle[app.bundleIdentifier]?.pids.append(process.processIdentifier)
            if process.isRunningOutput { byBundle[app.bundleIdentifier]?.playing = true }
        }
        return order.compactMap { bundle in
            guard let entry = byBundle[bundle],
                  entry.identity.isRegularApp || entry.playing
            else { return nil }
            return AudioSourceApp(
                bundleIdentifier: bundle,
                name: entry.identity.name,
                processObjectIDs: entry.objects,
                processIdentifiers: entry.pids,
                isPlaying: entry.playing
            )
        }
    }
}
