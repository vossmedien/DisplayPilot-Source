import Accelerate
import AVFoundation
import Foundation

/// Pure alignment maths, kept apart from audio I/O for testing.
enum AudioLatencyAlignment {
    /// Extra delay per device so that every device sounds with the slowest one.
    static func compensation(
        forMeasuredLatencies latencies: [String: Double],
        trims: [String: Double] = [:]
    ) -> [String: Double] {
        guard let slowest = latencies.values.max() else { return [:] }
        let delays = latencies.map { uid, latency in (uid, slowest - latency + (trims[uid] ?? 0)) }
        // Only positive delays are possible; shift so the earliest device gets none.
        let earliest = delays.map(\.1).min() ?? 0
        return Dictionary(uniqueKeysWithValues: delays.map { ($0.0, $0.1 - earliest) })
    }

    /// Index of the best match of `template` inside `signal`, or nil when the
    /// correlation peak is not clearly above the noise floor.
    /// `searchRange` limits the answer to physically possible arrivals (after
    /// the tone started), so music or noise before it cannot win.
    static func onsetIndex(of template: [Float], in signal: [Float], searchRange: Range<Int>? = nil) -> Int? {
        guard !template.isEmpty, signal.count > template.count else { return nil }
        let resultCount = signal.count - template.count + 1
        var correlation = [Float](repeating: 0, count: resultCount)
        signal.withUnsafeBufferPointer { signalPointer in
            template.withUnsafeBufferPointer { templatePointer in
                vDSP_conv(
                    signalPointer.baseAddress!, 1, templatePointer.baseAddress!, 1,
                    &correlation, 1, vDSP_Length(resultCount), vDSP_Length(template.count)
                )
            }
        }
        let range = (searchRange ?? 0..<resultCount).clamped(to: 0..<resultCount)
        guard !range.isEmpty else { return nil }
        let magnitudes = correlation.map(abs)
        let window = Array(magnitudes[range])
        guard let peak = window.max() else { return nil }
        var mean: Float = 0
        vDSP_meanv(magnitudes, 1, &mean, vDSP_Length(resultCount))
        guard peak > 0, peak > mean * 8 else { return nil }
        // The direct sound arrives first; later, sometimes stronger peaks are
        // room reflections. Take the first strong arrival and its local maximum.
        guard let first = range.first(where: { magnitudes[$0] >= peak * 0.5 }) else { return nil }
        let local = first..<min(first + template.count / 8, range.upperBound)
        return local.max { magnitudes[$0] < magnitudes[$1] } ?? first
    }

    /// Lowest share a device is turned down to (-26 dB).
    static let minimumBalancedGain = 0.05

    /// Amplitude factor per device so all sound as loud as the quietest one.
    static func balancedGains(forLevels levels: [String: Double]) -> [String: Double] {
        guard let quietest = levels.values.filter({ $0 > 0 }).min() else { return [:] }
        return levels.mapValues { $0 > 0 ? max(min(quietest / $0, 1), minimumBalancedGain) : 1 }
    }

    /// Turns one measurement through the playback engine into absolute
    /// settings. The engine applied `appliedDelays` and `appliedGains` while
    /// measuring, so a device's own latency is its arrival minus its delay and
    /// its full-gain level is its level divided by its gain. The results
    /// replace the previous ones instead of adding up: repeated calibrations
    /// used to pile up corrections until they hit the trim limit.
    static func calibration(
        arrivals: [String: Double],
        levels: [String: Double],
        appliedDelays: [String: Double],
        appliedGains: [String: Double]
    ) -> (latencies: [String: Double], gains: [String: Double]) {
        let latencies = Dictionary(uniqueKeysWithValues: arrivals.map { uid, arrival in
            (uid, arrival - (appliedDelays[uid] ?? 0))
        })
        // A level lost in the room noise says nothing: that device keeps its gain.
        let fullLevels = Dictionary(uniqueKeysWithValues: levels.compactMap { uid, level -> (String, Double)? in
            let gain = appliedGains[uid] ?? 1
            return gain > 0 && level > 0 ? (uid, level / gain) : nil
        })
        return (latencies, balancedGains(forLevels: fullLevels))
    }

    /// Largest arrival difference between the devices, in milliseconds.
    static func arrivalSpread(_ arrivals: [String: Double]) -> Double {
        guard let earliest = arrivals.values.min(), let latest = arrivals.values.max() else { return 0 }
        return latest - earliest
    }

    /// Loudness difference between the loudest and quietest device, in dB.
    static func levelSpreadDecibels(_ levels: [String: Double]) -> Double {
        let heard = levels.values.filter { $0 > 0 }
        guard let quietest = heard.min(), let loudest = heard.max() else { return 0 }
        return 20 * log10(loudest / quietest)
    }

    /// Logarithmic 250 Hz–6 kHz sweep with short raised-cosine fades. Its
    /// broad band gives a sharp arrival peak and a level that reflects how
    /// loud music sounds; the former 1.5–4.5 kHz sweep weighed only the
    /// treble and made small speakers seem as loud as full-range ones.
    static func chirp(sampleRate: Double, duration: Double = 0.12) -> [Float] {
        let count = Int(sampleRate * duration)
        let low = 250.0, high = 6_000.0
        let octaves = log(high / low)
        let fade = Int(sampleRate * 0.01)
        return (0..<count).map { index in
            let time = Double(index) / sampleRate
            let phase = 2 * Double.pi * low * duration / octaves * (exp(time / duration * octaves) - 1)
            let edge = min(index, count - 1 - index)
            let envelope = edge < fade ? 0.5 - 0.5 * cos(Double.pi * Double(edge) / Double(fade)) : 1
            return Float(sin(phase) * envelope)
        }
    }
}

/// Measures each output's acoustic latency and level with the default
/// microphone through DisplayPilot's own playback engine: a short sweep plays
/// on one device at a known host time, and its arrival in the recording gives
/// that device's total delay. The microphone runs only while a user-started
/// calibration is in progress.
final class AudioLatencyCalibrator: @unchecked Sendable {
    /// Arrival window after the tone when no device is delayed yet.
    static let baseSearchSeconds = 0.7

    enum CalibrationError: LocalizedError {
        case microphoneDenied
        case notHeard(String)

        var errorDescription: String? {
            switch self {
            case .microphoneDenied:
                L10n.string("audio.calibration.micDenied", "Für den automatischen Abgleich braucht DisplayPilot kurz das Mikrofon.")
            case .notHeard(let name):
                L10n.format("audio.calibration.notHeard", "Der Testton von %@ war nicht zu hören. Lauter stellen und erneut versuchen.", name)
            }
        }
    }

    private let lock = NSLock()
    private var recorded: [(hostTime: UInt64, samples: [Float])] = []

    static func requestMicrophoneAccess() async -> Bool {
        await AVCaptureDevice.requestAccess(for: .audio)
    }

    struct Result: Sendable {
        /// Median arrival time in milliseconds per device UID.
        var latencies: [String: Double] = [:]
        /// Median RMS level of the tone at the microphone per device UID.
        var levels: [String: Double] = [:]
        /// Devices that could not play the test tone at all.
        var unavailableUIDs: [String] = []
        /// Devices that played the tone but the microphone did not hear it.
        var unheardUIDs: [String] = []
    }

    /// `inject` makes one device play the test tone, keeps every device
    /// silent for the given seconds afterwards and returns the tone's host
    /// time. `searchSeconds` bounds the arrival after the tone starts; it must
    /// cover the device's own latency plus the delay the engine adds.
    func measureThroughEngine(
        uids: [String], repetitions: Int = 3, searchSeconds: Double,
        inject: @escaping @Sendable (String, Double) async -> UInt64?
    ) async throws -> Result {
        guard await Self.requestMicrophoneAccess() else { throw CalibrationError.microphoneDenied }
        var result = Result()
        for uid in uids {
            var samples: [(latency: Double, level: Double)] = []
            var played = false
            for _ in 0..<repetitions {
                try Task.checkCancellation()
                let sample = try await recordArrival(searchSeconds: searchSeconds) {
                    let hostTime = await inject(uid, searchSeconds)
                    if hostTime != nil { played = true }
                    return hostTime
                }
                if let sample { samples.append(sample) }
            }
            guard !samples.isEmpty else {
                if played { result.unheardUIDs.append(uid) } else { result.unavailableUIDs.append(uid) }
                continue
            }
            result.latencies[uid] = samples.map(\.latency).sorted()[samples.count / 2]
            result.levels[uid] = samples.map(\.level).sorted()[samples.count / 2]
        }
        return result
    }

    /// Records the microphone around `emit`, then returns the tone's arrival
    /// time after the returned host time and its level above the room noise.
    private func recordArrival(
        searchSeconds: Double, emit: () async -> UInt64?
    ) async throws -> (latency: Double, level: Double)? {
        let input = AVAudioEngine()
        let inputFormat = input.inputNode.outputFormat(forBus: 0)
        let sampleRate = inputFormat.sampleRate
        lock.withLock { recorded = [] }
        input.inputNode.installTap(onBus: 0, bufferSize: 1_024, format: inputFormat) { [weak self] buffer, when in
            guard let channel = buffer.floatChannelData?[0] else { return }
            let samples = Array(UnsafeBufferPointer(start: channel, count: Int(buffer.frameLength)))
            self?.lock.withLock { self?.recorded.append((when.hostTime, samples)) }
        }
        try input.start()
        defer {
            input.inputNode.removeTap(onBus: 0)
            input.stop()
        }

        try await Task.sleep(for: .milliseconds(250))
        // Returns once the tone and the silence after it have played.
        guard let startHostTime = await emit() else { return nil }
        // The injection wait swallows cancellation; never return a partial pass.
        try Task.checkCancellation()
        // Microphone buffers arrive a little after the sound.
        try await Task.sleep(for: .milliseconds(200))

        let chunks = lock.withLock { recorded }
        guard let firstHostTime = chunks.first?.hostTime else { return nil }
        let signal = chunks.flatMap(\.samples)
        let template = AudioLatencyAlignment.chirp(sampleRate: sampleRate)
        let startIndex = max(Int(
            (AVAudioTime.seconds(forHostTime: startHostTime) - AVAudioTime.seconds(forHostTime: firstHostTime)) * sampleRate
        ), 0)
        guard let onset = AudioLatencyAlignment.onsetIndex(
            of: template, in: signal, searchRange: startIndex..<(startIndex + Int(sampleRate * searchSeconds))
        ) else { return nil }
        let onsetSeconds = AVAudioTime.seconds(forHostTime: firstHostTime) + Double(onset) / sampleRate
        let tone = Self.meanSquare(signal, onset..<min(onset + template.count, signal.count))
        // Every device is silent just before the tone arrives: that is the room.
        let noise = Self.meanSquare(
            signal, max(onset - Int(sampleRate * 0.1), 0)..<max(onset - Int(sampleRate * 0.01), 0)
        )
        let level = max(tone - noise, 0).squareRoot()
        return ((onsetSeconds - AVAudioTime.seconds(forHostTime: startHostTime)) * 1_000, level)
    }

    private static func meanSquare(_ signal: [Float], _ range: Range<Int>) -> Double {
        guard !range.isEmpty else { return 0 }
        return signal[range].reduce(0) { $0 + Double($1 * $1) } / Double(range.count)
    }
}
