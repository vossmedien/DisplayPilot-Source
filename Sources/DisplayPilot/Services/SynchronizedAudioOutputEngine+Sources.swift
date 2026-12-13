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
        let peakBits = Atomic<UInt32>(0)
        var processes: [AudioObjectID]
        var procID: AudioDeviceIOProcID?
        private let scratch = UnsafeMutablePointer<Float>.allocate(capacity: SynchronizedAudioOutputEngine.maxFrames * 2)

        init(
            tap: SystemAudioTap.Tap, aggregateID: AudioObjectID, isGlobal: Bool,
            processes: [AudioObjectID], inputs: [AudioMixInput], sinkUIDs: [String], slots: [AudioMixSlot]
        ) {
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

    /// Adds, removes and retunes sources to match `specs` while playing.
    /// Changing a source's processes updates its tap in place (no gap). A
    /// source that cannot start is skipped; its id is returned.
    @discardableResult
    func setSources(_ specs: [SourceSpec]) -> [String] {
        guard let clockDeviceUID else { return specs.map(\.id) }
        var failed: [String] = []
        let wanted = Set(specs.map(\.id))
        for (id, source) in sources where !wanted.contains(id) {
            source.stop()
            sources.removeValue(forKey: id)
        }
        for spec in specs {
            if let source = sources[spec.id] {
                let processes = spec.processes
                if processes != source.processes {
                    SystemAudioTap.update(source.tap, processes: processes, isGlobal: source.isGlobal)
                    source.processes = processes
                }
                source.setGain(spec.gain)
            } else if let source = try? makeSource(spec, clockDeviceUID: clockDeviceUID) {
                sources[spec.id] = source
            } else {
                failed.append(spec.id)
            }
        }
        return failed
    }

    /// Index of `uid` among the global source's inputs, for the test tone.
    func testToneIndex(forSinkUID uid: String) -> Int? {
        sources.values.first(where: \.isGlobal)?.sinkUIDs.firstIndex(of: uid)
    }

    /// Peak level per source since the previous call, 0...1+ (linear, pre-gain).
    func takeSourcePeaks() -> [String: Float] {
        sources.mapValues { Float(bitPattern: $0.peakBits.exchange(0, ordering: .relaxed)) }
    }

    private func makeSource(_ spec: SourceSpec, clockDeviceUID: String) throws -> CaptureSource {
        let isGlobal: Bool
        let tap: SystemAudioTap.Tap
        switch spec.kind {
        case .global(let excluded):
            isGlobal = true
            tap = try SystemAudioTap.createGlobal(excluding: excluded)
        case .app(let processes):
            isGlobal = false
            tap = try SystemAudioTap.createApp(processes: processes)
        }
        let aggregateID: AudioObjectID
        do {
            aggregateID = try SystemAudioTap.makeReaderDevice(tapUUID: tap.uuid, clockDeviceUID: clockDeviceUID)
        } catch {
            AudioHardwareDestroyProcessTap(tap.id)
            throw error
        }
        let sourceRate: Double
        do {
            sourceRate = try SystemAudioTap.sampleRate(of: tap.id)
        } catch {
            AudioHardwareDestroyAggregateDevice(aggregateID)
            AudioHardwareDestroyProcessTap(tap.id)
            throw error
        }
        var inputs: [AudioMixInput] = []
        var sinkUIDs: [String] = []
        var slots: [AudioMixSlot] = []
        for sink in sinks {
            guard let slot = sink.slots.first(where: \.isReusable) else { continue }
            let input = AudioMixInput(
                capacityFrames: Int(sourceRate * 2),
                sourceRate: sourceRate,
                rateRatio: sourceRate / sink.sampleRate,
                gain: spec.gain
            )
            DisplayPilotLog.audio.info(
                "Audio source captureRate=\(sourceRate, privacy: .public) sinkRate=\(sink.sampleRate, privacy: .public) rateRatio=\(input.rateRatio, privacy: .public)"
            )
            // Pre-fill the device's delay, so it never drains before audio arrives.
            input.ring.writeSilence(frames: input.sourceFrames(
                forOutputFrames: sink.targetFrames.load(ordering: .relaxed) + Self.safetyFrames
            ))
            inputs.append(input)
            sinkUIDs.append(sink.uid)
            slots.append(slot)
        }
        let source = CaptureSource(
            tap: tap, aggregateID: aggregateID, isGlobal: isGlobal,
            processes: spec.processes, inputs: inputs, sinkUIDs: sinkUIDs, slots: slots
        )
        if isGlobal { testTone.prepare(sampleRate: sourceRate) }
        let testTone = self.testTone
        let master = self.master
        var procID: AudioDeviceIOProcID?
        let status = AudioDeviceCreateIOProcIDWithBlock(&procID, aggregateID, nil) { _, input, _, _, _ in
            source.capture(input, testTone: testTone, masterGain: Float(bitPattern: master.bits.load(ordering: .relaxed)))
        }
        guard status == noErr, let procID else {
            source.stop()
            throw EngineError.coreAudio("tap-io", status)
        }
        source.procID = procID
        for (slot, input) in zip(slots, inputs) { slot.attach(input) }
        let startStatus = AudioDeviceStart(aggregateID, procID)
        guard startStatus == noErr else {
            source.stop()
            throw EngineError.coreAudio("tap-start", startStatus)
        }
        return source
    }
}

extension SynchronizedAudioOutputEngine.SourceSpec {
    var processes: [AudioObjectID] {
        switch kind {
        case .global(let excluded): excluded
        case .app(let processes): processes
        }
    }
}
