import CoreAudio
import Foundation
import Synchronization

extension SynchronizedAudioOutputEngine {
    /// One process tap with its private reader device. Its IO thread writes
    /// every captured block into one mix input per sink.
    final class CaptureSource: @unchecked Sendable {
        let tap: SystemAudioTap.Tap
        let aggregateID: AudioObjectID
        let isGlobal: Bool
        /// One per sink that had a free mix slot; `sinkUIDs` names each one.
        let inputs: [AudioMixInput]
        let sinkUIDs: [String]
        let slots: [AudioMixSlot]
        /// What the tap was built for; a change means building a new one.
        let targets: [ObjectIdentifier]
        let clockDeviceUID: String
        let clockDeviceID: AudioObjectID?
        let sampleRate: Double
        let peakBits = Atomic<UInt32>(0)
        var processes: [AudioObjectID]
        var procID: AudioDeviceIOProcID?
        private let scratch = UnsafeMutablePointer<Float>.allocate(capacity: SynchronizedAudioOutputEngine.maxFrames * 2)

        init(
            tap: SystemAudioTap.Tap, aggregateID: AudioObjectID, isGlobal: Bool,
            processes: [AudioObjectID], inputs: [AudioMixInput], sinkUIDs: [String], slots: [AudioMixSlot],
            targets: [ObjectIdentifier], clockDeviceUID: String, sampleRate: Double
        ) {
            self.targets = targets
            self.clockDeviceUID = clockDeviceUID
            clockDeviceID = MultiOutputAudioService.deviceID(forUID: clockDeviceUID)
            self.sampleRate = sampleRate
            self.sinkUIDs = sinkUIDs
            self.tap = tap
            self.aggregateID = aggregateID
            self.isGlobal = isGlobal
            self.processes = processes
            self.inputs = inputs
            self.slots = slots
        }

        deinit { scratch.deallocate() }

        func setGain(_ gain: Float) {
            for input in inputs { input.targetGain = gain }
        }

        /// Stops capture before releasing the device mix slots, so no IO cycle
        /// writes a ring after its slot went inactive.
        func stop() {
            if let procID {
                AudioDeviceStop(aggregateID, procID)
                AudioDeviceDestroyIOProcID(aggregateID, procID)
            }
            procID = nil
            for slot in slots { slot.detach() }
            AudioHardwareDestroyAggregateDevice(aggregateID)
            AudioHardwareDestroyProcessTap(tap.id)
        }

        /// Real-time capture: interleaves, meters and fans out one block.
        func capture(_ input: UnsafePointer<AudioBufferList>, testTone: TestToneInjection, masterGain: Float) {
            let buffers = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: input))
            guard let first = buffers.first, let left = first.mData?.assumingMemoryBound(to: Float.self) else { return }
            let samples: UnsafePointer<Float>
            let count: Int
            if first.mNumberChannels >= 2 {
                samples = UnsafePointer(left)
                count = min(Int(first.mDataByteSize) / MemoryLayout<Float>.size, SynchronizedAudioOutputEngine.maxFrames * 2)
            } else {
                // Non-interleaved tap: one buffer per channel.
                let frames = min(Int(first.mDataByteSize) / MemoryLayout<Float>.size, SynchronizedAudioOutputEngine.maxFrames)
                let right = buffers.count > 1 ? buffers[1].mData?.assumingMemoryBound(to: Float.self) ?? left : left
                for frame in 0..<frames {
                    scratch[frame * 2] = left[frame]
                    scratch[frame * 2 + 1] = right[frame]
                }
                samples = UnsafePointer(scratch)
                count = frames * 2
            }
            var peak: Float = 0
            for index in 0..<count { peak = max(peak, abs(samples[index])) }
            if peak > Float(bitPattern: peakBits.load(ordering: .relaxed)) {
                peakBits.store(peak.bitPattern, ordering: .relaxed)
            }
            // During calibration the global source plays the test tone and
            // every app source stays silent, so the microphone hears only it.
            if isGlobal {
                if testTone.write(into: inputs, frames: count / 2, masterGain: masterGain) { return }
            } else if testTone.isActive {
                for input in inputs { input.ring.writeSilence(frames: count / 2) }
                return
            }
            for input in inputs { input.ring.write(samples, count: count) }
        }
    }
}
