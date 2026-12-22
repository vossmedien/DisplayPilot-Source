import CoreAudio
import Foundation
import Synchronization

extension SynchronizedAudioOutputEngine {
    /// Adds, removes and retunes sources to match `specs` while playing.
    /// Changing a source's processes updates its tap in place (no gap); moving
    /// it to another device builds a new tap. A source that cannot start is
    /// not tapped; its id is returned.
    @discardableResult
    func setSources(_ specs: [SourceSpec]) -> [String] {
        guard let clockDeviceUID else { return specs.map(\.id) }
        return AudioSourceReconciler.apply(
            specs, to: &sources,
            isCurrent: { isCurrent($0, for: $1, clockDeviceUID: clockDeviceUID) },
            retune: { source, spec in
                if spec.processes != source.processes {
                    SystemAudioTap.update(source.tap, processes: spec.processes, isGlobal: source.isGlobal)
                    source.processes = spec.processes
                }
                source.setGain(spec.gain)
            },
            make: { try makeSource($0, clockDeviceUID: clockDeviceUID) },
            stop: { $0.stop() }
        )
    }

    private func isCurrent(_ source: CaptureSource, for spec: SourceSpec, clockDeviceUID: String) -> Bool {
        guard source.targets == Self.targets(for: spec, in: sinks).map(ObjectIdentifier.init),
              source.clockDeviceUID == clockDeviceUID
        else { return false }
        // Sources of a single device outlive device changes elsewhere, so their
        // clock and capture format can go stale without an engine restart.
        guard spec.sinkUID != nil else { return true }
        return source.clockDeviceID == MultiOutputAudioService.deviceID(forUID: clockDeviceUID)
            && (try? SystemAudioTap.sampleRate(of: source.tap.id)) ?? source.sampleRate == source.sampleRate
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
        let targets = Self.targets(for: spec, in: sinks)
        for sink in targets {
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
        // A tap mutes its app, so it must never exist without a device to play on.
        guard !inputs.isEmpty else {
            AudioHardwareDestroyAggregateDevice(aggregateID)
            AudioHardwareDestroyProcessTap(tap.id)
            throw EngineError.coreAudio("tap-sink", kAudioHardwareBadDeviceError)
        }
        let source = CaptureSource(
            tap: tap, aggregateID: aggregateID, isGlobal: isGlobal,
            processes: spec.processes, inputs: inputs, sinkUIDs: sinkUIDs, slots: slots,
            targets: targets.map(ObjectIdentifier.init), clockDeviceUID: clockDeviceUID, sampleRate: sourceRate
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
