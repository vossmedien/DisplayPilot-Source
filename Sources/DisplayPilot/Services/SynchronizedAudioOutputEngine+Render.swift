import CoreAudio
import Foundation

extension SynchronizedAudioOutputEngine {
    /// Gain ramp length for level changes and newly routed sources.
    static let gainRampSeconds = 0.02

    func startRendering(_ sink: Sink) throws {
        let master = self.master
        var procID: AudioDeviceIOProcID?
        let status = AudioDeviceCreateIOProcIDWithBlock(&procID, sink.deviceID, nil) { _, _, _, output, _ in
            Self.render(sink, master: master, into: output)
        }
        guard status == noErr, let procID else { throw EngineError.coreAudio("device-io", status) }
        sink.procID = procID
    }

    /// Real-time: never allocates, locks or logs.
    private static func render(_ sink: Sink, master: GainBox, into output: UnsafeMutablePointer<AudioBufferList>) {
        let buffers = UnsafeMutableAudioBufferListPointer(output)
        for buffer in buffers {
            guard let data = buffer.mData?.assumingMemoryBound(to: Float.self) else { continue }
            data.update(repeating: 0, count: Int(buffer.mDataByteSize) / MemoryLayout<Float>.size)
        }
        guard let first = buffers.first, let data = first.mData?.assumingMemoryBound(to: Float.self) else { return }
        let channels = Int(max(first.mNumberChannels, 1))
        let frames = min(Int(first.mDataByteSize) / MemoryLayout<Float>.size / channels, maxFrames)
        // Mono buffers per channel (non-interleaved) take left and right separately.
        let rightBuffer = channels == 1 && buffers.count > 1 ? buffers[1].mData?.assumingMemoryBound(to: Float.self) : nil

        let mix = sink.mix
        mix.update(repeating: 0, count: frames * 2)
        // Hold every source at the device's target delay; each resampler
        // follows its own source clock smoothly.
        // Generation before target: a new generation always comes with its target.
        let generation = sink.delayGeneration.load(ordering: .acquiring)
        let target = sink.targetFrames.load(ordering: .relaxed) + safetyFrames
        let rampStep = Float(1 / (gainRampSeconds * sink.sampleRate))
        for slot in sink.slots where slot.isActive {
            guard let input = slot.input else { continue }
            let fillError = input.ring.interpolatedFrames(sampleRate: input.sourceRate, blockFrames: captureBlockFrames)
                - input.sourceFrames(forOutputFrames: frames + target)
            let targetGain = input.targetGain
            let retarget = input.delayGeneration != generation
            input.delayGeneration = generation
            input.resampler.render(
                frames: frames, fillError: fillError, from: input.ring, rateRatio: input.rateRatio, retarget: retarget
            ) { frame, left, right in
                let delta = targetGain - input.currentGain
                if delta != 0 { input.currentGain += min(max(delta, -rampStep), rampStep) }
                mix[frame * 2] += left * input.currentGain
                mix[frame * 2 + 1] += right * input.currentGain
            }
        }

        let gain = Float(bitPattern: sink.gainBits.load(ordering: .relaxed))
            * Float(bitPattern: master.bits.load(ordering: .relaxed))
        let role = sink.channelRole.load(ordering: .relaxed)
        for frame in 0..<frames {
            let (mappedLeft, mappedRight) = AudioChannelRole.map(mix[frame * 2], mix[frame * 2 + 1], rawRole: role)
            let left = AudioSoftLimiter.limit(mappedLeft * gain)
            let right = AudioSoftLimiter.limit(mappedRight * gain)
            data[frame * channels] = left
            if channels > 1 { data[frame * channels + 1] = right }
            rightBuffer?[frame] = right
        }
    }
}

/// Keeps boosted or summed sources from clipping: transparent below the knee,
/// then a smooth curve that approaches but never exceeds full scale.
enum AudioSoftLimiter {
    static let knee: Float = 0.9

    @inline(__always)
    static func limit(_ sample: Float) -> Float {
        let magnitude = abs(sample)
        guard magnitude > knee else { return sample }
        let headroom = 1 - knee
        let limited = knee + headroom * tanh((magnitude - knee) / headroom)
        return sample < 0 ? -limited : limited
    }
}
