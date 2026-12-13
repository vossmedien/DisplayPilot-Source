import CoreAudio
import Foundation
import Synchronization

/// Plays the calibration sweep through the real playback path: while active,
/// the capture callback feeds silence, then the tone to one device, then
/// silence again, and silence to all others, so the microphone measures
/// exactly what listeners hear. The silence before and after keeps music out
/// of the recording: every device has played out its music before the tone
/// arrives and none resumes before the slowest arrival has been recorded.
final class TestToneInjection: @unchecked Sendable {
    /// Fits the 0.12 s sweep at 192 kHz and the largest capture block.
    private static let maxFrames = 32_768
    /// Longer than any device's own latency, so the room is quiet before the tone.
    static let leadInSeconds = 0.5
    /// Lowest shared level the tone's boost can compensate.
    static let minimumMasterGain: Float = 0.02
    private let target = Atomic<Int>(-1)
    private let position = Atomic<Int>(0)
    private let tailFrames = Atomic<Int>(0)
    private let startHostTime = Atomic<UInt64>(0)
    private let tone = UnsafeMutablePointer<Float>.allocate(capacity: maxFrames)
    private let chunk = UnsafeMutablePointer<Float>.allocate(capacity: maxFrames * 2)
    private let silence = UnsafeMutablePointer<Float>.allocate(capacity: maxFrames * 2)
    private var toneFrames = 0
    private var leadInFrames = 0
    private var sampleRate = 48_000.0

    init() {
        silence.initialize(repeating: 0, count: Self.maxFrames * 2)
    }

    deinit {
        tone.deallocate()
        chunk.deallocate()
        silence.deallocate()
    }

    /// Called before capture starts; never from the real-time thread.
    func prepare(sampleRate: Double) {
        let samples = AudioLatencyAlignment.chirp(sampleRate: sampleRate).prefix(Self.maxFrames)
        for (index, sample) in samples.enumerated() { tone[index] = sample * 0.6 }
        toneFrames = samples.count
        leadInFrames = Int(sampleRate * Self.leadInSeconds)
        self.sampleRate = sampleRate
    }

    /// Real-time: writes the next injection block if one is running. The
    /// tone is pre-scaled against the shared level, which the render path
    /// applies afterwards, so it sounds at a fixed, measurable level even when
    /// the music is turned down.
    func write(into inputs: [AudioMixInput], frames: Int, masterGain: Float) -> Bool {
        let index = target.load(ordering: .acquiring)
        guard index >= 0, index < inputs.count, frames <= Self.maxFrames else { return false }
        let offset = position.load(ordering: .relaxed)
        if offset <= leadInFrames, leadInFrames < offset + frames {
            // Host time of the tone's first frame inside this block.
            let ahead = UInt64(Double(leadInFrames - offset) / sampleRate * 1_000_000_000)
            startHostTime.store(mach_absolute_time() + AudioConvertNanosToHostTime(ahead), ordering: .releasing)
        }
        let boost = 1 / max(masterGain, Self.minimumMasterGain)
        for frame in 0..<frames {
            let toneIndex = offset + frame - leadInFrames
            let sample = toneIndex >= 0 && toneIndex < toneFrames ? tone[toneIndex] * boost : 0
            chunk[frame * 2] = sample
            chunk[frame * 2 + 1] = sample
        }
        for (inputIndex, input) in inputs.enumerated() {
            input.ring.write(UnsafePointer(inputIndex == index ? chunk : silence), count: frames * 2)
        }
        position.store(offset + frames, ordering: .relaxed)
        if offset + frames >= leadInFrames + toneFrames + tailFrames.load(ordering: .relaxed) {
            target.store(-1, ordering: .releasing)
        }
        return true
    }

    /// True while an injection runs; app sources stay silent meanwhile.
    var isActive: Bool { target.load(ordering: .relaxed) >= 0 }

    /// Plays the tone on the input at `index`, keeping every device silent
    /// for `tailSeconds` afterwards, and returns the tone's host time once
    /// the injection has finished.
    func play(onSinkAt index: Int, tailSeconds: Double) async -> UInt64? {
        position.store(0, ordering: .relaxed)
        startHostTime.store(0, ordering: .relaxed)
        tailFrames.store(Int(tailSeconds * sampleRate), ordering: .relaxed)
        target.store(index, ordering: .releasing)
        let deadline = Self.leadInSeconds + Double(toneFrames) / sampleRate + tailSeconds + 1
        for _ in 0..<Int(deadline * 100) {
            try? await Task.sleep(for: .milliseconds(10))
            if target.load(ordering: .acquiring) < 0 {
                let hostTime = startHostTime.load(ordering: .acquiring)
                return hostTime > 0 ? hostTime : nil
            }
        }
        target.store(-1, ordering: .releasing)
        return nil
    }
}
