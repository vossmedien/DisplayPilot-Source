import Foundation

/// Volume of an output that macOS cannot set, e.g. a TV whose HDMI audio
/// follows the TV's own volume (webOS).
@MainActor
protocol ExternalOutputVolumeControlling: AnyObject {
    func canControlVolume(ofAudioOutputUID uid: String) -> Bool
    func volume(ofAudioOutputUID uid: String) async -> Double?
    func setVolume(_ volume: Double, ofAudioOutputUID uid: String) async -> Bool
}

extension MultiOutputAudioStore {
    /// A calibration raises a TV at most this far above the user's own
    /// setting and never above `maximumExternalVolume`, so a TV far from the
    /// microphone cannot be driven to an uncomfortable level.
    static let maximumExternalRaise = 0.2
    static let maximumExternalVolume = 0.4
    /// Others turned down by more than this (about 2 dB) make a raise worthwhile.
    static let externalRaiseThreshold = 0.8
    /// First step to learn how many dB one unit of the TV's volume adds.
    static let externalProbeStep = 0.05

    struct ExternalRaise: Equatable {
        let name: String
        let from: Double
        let to: Double
    }

    /// When the quietest heard device is a TV whose own volume DisplayPilot
    /// controls, raises the TV instead of keeping every other device turned
    /// down. The TV's volume scale is unknown, so one small probe step is
    /// measured first; the rest follows from its dB per unit. The previous
    /// volume is restored when playing together ends.
    func raiseQuietestExternalDevice(
        after pass: CalibrationPass, heard: Set<String>, among targets: [AudioOutputDevice]
    ) async throws -> ExternalRaise? {
        let heardTargets = targets.filter { heard.contains($0.uid) }
        guard let external = externalOutputVolume,
              let quietest = heardTargets.first(where: { gain(for: $0.uid) >= 1 }),
              external.canControlVolume(ofAudioOutputUID: quietest.uid),
              let loudestOther = heardTargets.filter({ $0.uid != quietest.uid }).map({ gain(for: $0.uid) }).max(),
              loudestOther < Self.externalRaiseThreshold,
              let level = pass.result.levels[quietest.uid], level > 0,
              let start = await external.volume(ofAudioOutputUID: quietest.uid)
        else { return nil }
        // The limit follows the user's own setting, so repeated calibrations cannot ratchet up.
        let original = state.previousExternalVolumeByUID[quietest.uid] ?? start
        let limit = min(original + Self.maximumExternalRaise, Self.maximumExternalVolume)
        guard limit > start + 0.005 else { return nil }

        let neededDecibels = -20 * log10(loudestOther)
        let startLevel = level / (pass.gains[quietest.uid] ?? 1)
        let probe = min(start + Self.externalProbeStep, limit)
        // Recorded before the first write, so an interruption can always restore it.
        updateState { state in
            if state.previousExternalVolumeByUID[quietest.uid] == nil {
                state.previousExternalVolumeByUID[quietest.uid] = start
            }
        }
        try Task.checkCancellation()
        guard await external.setVolume(probe, ofAudioOutputUID: quietest.uid) else { return nil }
        updateState { $0.raisedExternalVolumeByUID[quietest.uid] = probe }
        try await Task.sleep(for: .milliseconds(600))
        let probed = try await measure([quietest], repetitions: 3)
        guard let probedLevel = probed.result.levels[quietest.uid], probedLevel > 0 else {
            return ExternalRaise(name: quietest.name, from: start, to: probe)
        }
        let gainedDecibels = 20 * log10(probedLevel / gain(for: quietest.uid) / startLevel)
        guard let target = Self.externalVolumeTarget(
            start: start, probe: probe, limit: limit, neededDecibels: neededDecibels, gainedDecibels: gainedDecibels
        ) else {
            // No measurable change: the TV may not be what the microphone hears.
            if await external.setVolume(start, ofAudioOutputUID: quietest.uid) {
                updateState { $0.raisedExternalVolumeByUID[quietest.uid] = start }
            }
            return nil
        }
        if target > probe + 0.005 {
            try Task.checkCancellation()
            guard await external.setVolume(target, ofAudioOutputUID: quietest.uid) else {
                return ExternalRaise(name: quietest.name, from: start, to: probe)
            }
            updateState { $0.raisedExternalVolumeByUID[quietest.uid] = target }
            try await Task.sleep(for: .milliseconds(600))
        }
        return ExternalRaise(name: quietest.name, from: start, to: max(target, probe))
    }

    /// Volume that adds `neededDecibels` in total, extrapolated from the
    /// probe step; nil when the probe changed the level by less than 5 dB per
    /// full scale (about 0.05 dB per step), i.e. not measurably.
    nonisolated static func externalVolumeTarget(
        start: Double, probe: Double, limit: Double, neededDecibels: Double, gainedDecibels: Double
    ) -> Double? {
        let decibelsPerUnit = gainedDecibels / (probe - start)
        guard probe > start, decibelsPerUnit > 5 else { return nil }
        return min(max(probe + (neededDecibels - gainedDecibels) / decibelsPerUnit, probe), limit)
    }

    /// Restores TVs that a calibration raised (macOS cannot set their volume).
    /// A TV that cannot be reached now, e.g. while the screen is locked,
    /// keeps its entry and is restored on the next stop.
    func restoreExternalVolumes() async {
        guard let external = externalOutputVolume else { return }
        for (uid, volume) in state.previousExternalVolumeByUID
        where external.canControlVolume(ofAudioOutputUID: uid) {
            var changedByUser = false
            if let raised = state.raisedExternalVolumeByUID[uid],
               let current = await external.volume(ofAudioOutputUID: uid) {
                changedByUser = abs(current - raised) > 0.02
            }
            var isResolved = changedByUser
            if !changedByUser { isResolved = await external.setVolume(volume, ofAudioOutputUID: uid) }
            if isResolved {
                updateState {
                    $0.previousExternalVolumeByUID[uid] = nil
                    $0.raisedExternalVolumeByUID[uid] = nil
                }
            }
        }
    }

    func externalRaiseNote(_ raise: ExternalRaise) -> String {
        L10n.format(
            "audio.calibration.externalRaised",
            "%@ von %d auf %d lauter gestellt, damit die anderen Geräte nicht stark gedämpft werden.",
            raise.name, Int((raise.from * 100).rounded()), Int((raise.to * 100).rounded())
        )
    }
}
