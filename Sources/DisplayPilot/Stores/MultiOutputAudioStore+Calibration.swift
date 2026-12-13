import Foundation

extension MultiOutputAudioStore {
    /// Arrival differences below this do not sound like an echo.
    static let alignmentToleranceMilliseconds = 15.0
    /// Loudness differences below this are hard to tell apart.
    static let loudnessToleranceDecibels = 2.0

    /// Measures every selected device with the microphone through the real
    /// playback path, then aligns delay and loudness. Starts playing together
    /// first when needed: only that path, at the full hardware volume it
    /// uses, gives values that still hold while playing.
    func calibrate() {
        let targets = selectedConnectedDevices
        guard targets.count >= 2, !isCalibrating, !isWorking else { return }
        isCalibrating = true
        lastError = nil
        calibrationTask = Task { @MainActor [weak self] in
            await self?.runCalibration(targets)
            self?.isCalibrating = false
            self?.applyMasterGain()
        }
    }

    private func runCalibration(_ targets: [AudioOutputDevice]) async {
        if !isActive {
            guard await startPlayback(), isActive else { return }
        }
        applyMasterGain()
        do {
            // Measure and align, then check the result with a quick pass; only
            // a check outside the tolerance pays for one more full pass.
            let first = try await measure(targets, repetitions: 3)
            guard var heard = apply(first, among: targets) else { return }
            // A quiet TV with its own volume is raised instead; align again with it.
            let raise = try await raiseQuietestExternalDevice(after: first, heard: heard, among: targets)
            if raise != nil {
                let raised = try await measure(targets, repetitions: 3)
                guard let heardRaised = apply(raised, among: targets) else { return }
                heard = heardRaised
            }
            var check = try await measure(targets, repetitions: 1)
            var corrected = false
            if !isWithinTolerance(check.result) {
                let second = try await measure(targets, repetitions: 3)
                guard let heardAgain = apply(second, among: targets) else { return }
                heard = heardAgain
                check = try await measure(targets, repetitions: 1)
                corrected = true
            }
            lastMessage = [
                resultLine(check.result),
                raise.map(externalRaiseNote),
                corrected
                    ? L10n.string("audio.calibration.corrected", "Ein zweiter Durchgang hat nachjustiert.")
                    : nil,
                quietestDeviceNote(among: targets.filter { heard.contains($0.uid) }),
                notes(for: check.result, among: targets)
            ].compactMap { $0 }.joined(separator: " ")
        } catch is CancellationError {
        } catch {
            lastError = error.localizedDescription
        }
    }

    struct CalibrationPass {
        var result: AudioLatencyCalibrator.Result
        var delays: [String: Double]
        var gains: [String: Double]
    }

    func measure(_ targets: [AudioOutputDevice], repetitions: Int) async throws -> CalibrationPass {
        let delays = Dictionary(uniqueKeysWithValues: targets.map { ($0.uid, compensationMilliseconds(for: $0.uid)) })
        let gains = Dictionary(uniqueKeysWithValues: targets.map { ($0.uid, gain(for: $0.uid)) })
        let result = try await calibrator.measureThroughEngine(
            uids: targets.map(\.uid),
            repetitions: repetitions,
            searchSeconds: AudioLatencyCalibrator.baseSearchSeconds + (delays.values.max() ?? 0) / 1_000
        ) { uid, tailSeconds in
            await AudioRouter.shared.injectTestTone(uid: uid, tailSeconds: tailSeconds)
        }
        return CalibrationPass(result: result, delays: delays, gains: gains)
    }

    /// Stores the measured absolute values and replaces the manual trims of
    /// the measured devices. Returns the heard devices; nil when fewer than
    /// two were heard.
    private func apply(_ pass: CalibrationPass, among targets: [AudioOutputDevice]) -> Set<String>? {
        guard pass.result.latencies.count >= 2 else {
            lastError = notes(for: pass.result, among: targets)
                ?? AudioLatencyCalibrator.CalibrationError.notHeard(targets.map(\.name).joined(separator: ", ")).errorDescription
            return nil
        }
        let aligned = AudioLatencyAlignment.calibration(
            arrivals: pass.result.latencies, levels: pass.result.levels,
            appliedDelays: pass.delays, appliedGains: pass.gains
        )
        updateState { state in
            state.latencyMillisecondsByUID.merge(aligned.latencies) { $1 }
            for uid in aligned.latencies.keys { state.trimMillisecondsByUID[uid] = nil }
            state.gainByUID.merge(aligned.gains) { $1 }
            state.usesMeasuredLatency = true
        }
        applyOutputs()
        return Set(aligned.latencies.keys)
    }

    /// Spread of the check pass; nothing to claim with fewer than two heard.
    private func resultLine(_ result: AudioLatencyCalibrator.Result) -> String? {
        guard result.latencies.count >= 2 else { return nil }
        return L10n.format(
            "audio.calibration.result",
            "Abgeglichen: Laufzeiten bis auf %d ms, Lautstärken bis auf %@ dB gleich.",
            Int(AudioLatencyAlignment.arrivalSpread(result.latencies).rounded()),
            String(format: "%.1f", locale: .current, AudioLatencyAlignment.levelSpreadDecibels(unclampedLevels(result.levels)))
        )
    }

    /// A device already at the lowest share cannot get quieter; its surplus
    /// loudness is reported by the quietest-device hint, not retried.
    private func unclampedLevels(_ levels: [String: Double]) -> [String: Double] {
        levels.filter { gain(for: $0.key) > AudioLatencyAlignment.minimumBalancedGain }
    }

    /// Loudness follows the quietest device. When it is so quiet that others
    /// sit at the lowest share, only turning it up at the device itself (a TV
    /// on HDMI has no Mac volume) brings the whole set back to a usable level.
    private func quietestDeviceNote(among targets: [AudioOutputDevice]) -> String? {
        let gains = targets.map { ($0, gain(for: $0.uid)) }
        guard gains.contains(where: { $0.1 <= AudioLatencyAlignment.minimumBalancedGain }),
              let quietest = gains.first(where: { $0.1 >= 1 })?.0
        else { return nil }
        return L10n.format(
            "audio.calibration.quietest",
            "%@ ist viel leiser als die anderen Geräte, deshalb sind diese stark gedämpft. %@ am Gerät lauter stellen und erneut abgleichen.",
            quietest.name, quietest.name
        )
    }

    private func isWithinTolerance(_ result: AudioLatencyCalibrator.Result) -> Bool {
        result.latencies.count >= 2
            && AudioLatencyAlignment.arrivalSpread(result.latencies) <= Self.alignmentToleranceMilliseconds
            && AudioLatencyAlignment.levelSpreadDecibels(unclampedLevels(result.levels)) <= Self.loudnessToleranceDecibels
    }

    private func notes(for result: AudioLatencyCalibrator.Result, among devices: [AudioOutputDevice]) -> String? {
        let unheard = devices.filter { result.unheardUIDs.contains($0.uid) }.map(\.name)
        let parts = [
            unheard.isEmpty
                ? nil
                : AudioLatencyCalibrator.CalibrationError.notHeard(unheard.joined(separator: ", ")).errorDescription,
            unavailableNote(result.unavailableUIDs, among: devices)
        ].compactMap { $0 }
        return parts.isEmpty ? nil : parts.joined(separator: " ")
    }

    func unavailableNote(_ uids: [String], among devices: [AudioOutputDevice]) -> String? {
        let names = devices.filter { uids.contains($0.uid) }.map(\.name)
        guard !names.isEmpty else { return nil }
        return L10n.format(
            "audio.multiOutput.unavailable",
            "%@ kann keinen Ton ausgeben (keine Lautsprecher oder Tonausgang aus).",
            names.joined(separator: ", ")
        )
    }
}
