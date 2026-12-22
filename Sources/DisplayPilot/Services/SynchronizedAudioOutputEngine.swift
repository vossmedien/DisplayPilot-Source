import CoreAudio
import Foundation
import Synchronization

/// DisplayPilot's single audio path. Capture sources (a global tap while
/// playing on several devices, one tap per app with its own level or output)
/// feed every output device ("sink") or one of them; each sink mixes its sources with a real per-device
/// delay, gain and channel role. macOS multi-output devices cannot delay a
/// fast speaker to match a TV and cannot scale single apps, so DisplayPilot
/// captures with process taps (tapped apps muted at their original output)
/// and renders every device itself.
///
/// Not thread-safe for control calls: the `AudioRouter` serializes them.
final class SynchronizedAudioOutputEngine: @unchecked Sendable {
    struct Output: Sendable, Equatable {
        let uid: String
        var delayMilliseconds: Double
        var gain: Float
        var channelRole: AudioChannelRole = .stereo
    }

    struct SourceSpec: Sendable, Equatable {
        enum Kind: Sendable, Equatable {
            /// All other audio; `excluding` are processes with their own source.
            case global(excluding: [AudioObjectID])
            case app(processes: [AudioObjectID])
        }

        let id: String
        var kind: Kind
        var gain: Float
        /// The one device this source plays on; nil feeds every device.
        var sinkUID: String? = nil
    }

    enum EngineError: LocalizedError {
        case coreAudio(String, OSStatus)
        case deviceMissing(String)

        var errorDescription: String? {
            switch self {
            case .coreAudio(let step, let status):
                L10n.format("audio.engine.error", "Audioausgabe konnte nicht starten (%@, %d).", step, Int(status))
            case .deviceMissing:
                MultiOutputAudioError.deviceMissing.errorDescription
            }
        }
    }

    final class Sink: @unchecked Sendable {
        static let slotCount = 24
        let uid: String
        let deviceID: AudioObjectID
        let sampleRate: Double
        let gainBits: Atomic<UInt32>
        let targetFrames: Atomic<Int>
        /// Bumped after every delay change, so each source jumps to the new
        /// delay at once instead of drifting there over seconds.
        let delayGeneration = Atomic<Int>(0)
        let channelRole: Atomic<Int>
        let slots = (0..<slotCount).map { _ in AudioMixSlot() }
        /// Pre-allocated stereo mix bus, so the render callback never allocates.
        let mix = UnsafeMutablePointer<Float>.allocate(capacity: SynchronizedAudioOutputEngine.maxFrames * 2)
        var procID: AudioDeviceIOProcID?

        init(uid: String, deviceID: AudioObjectID, sampleRate: Double, output: Output) {
            self.uid = uid
            self.deviceID = deviceID
            self.sampleRate = sampleRate
            gainBits = Atomic(output.gain.bitPattern)
            targetFrames = Atomic(Int(output.delayMilliseconds / 1_000 * sampleRate))
            channelRole = Atomic(output.channelRole.rawIndex)
        }

        deinit { mix.deallocate() }
    }

    /// Frames kept buffered beyond the requested delay to absorb scheduling jitter.
    static let safetyFrames = 1_024
    static let maxFrames = 16_384
    /// Upper bound for interpolating the fill level between two capture blocks.
    static let captureBlockFrames = 1_024

    final class GainBox: @unchecked Sendable {
        let bits = Atomic<UInt32>(Float(1).bitPattern)
    }

    let master = GainBox()
    var sinks: [Sink] = []
    var sources: [String: CaptureSource] = [:]
    var clockDeviceUID: String?
    let testTone = TestToneInjection()

    var isRunning: Bool { !sinks.isEmpty }

    var masterGain: Float {
        get { Float(bitPattern: master.bits.load(ordering: .relaxed)) }
        set { master.bits.store(min(max(newValue, 0), 1).bitPattern, ordering: .relaxed) }
    }

    /// Starts rendering on `outputs` (silence until sources are added).
    /// Devices keep their native rate and sources are resampled. Forcing a
    /// clock rate can also degrade subsequent native Bluetooth playback.
    /// Returns the UIDs of devices that could not play (e.g. a
    /// monitor without speakers); the others keep playing.
    @discardableResult
    func start(outputs: [Output], clockDeviceUID: String) throws -> [String] {
        stop()
        guard let clockID = MultiOutputAudioService.deviceID(forUID: clockDeviceUID) else {
            throw EngineError.deviceMissing(clockDeviceUID)
        }
        let clockRate = MultiOutputAudioService.nominalSampleRate(clockID) ?? 48_000
        var failed: [String] = []
        for output in outputs {
            guard let deviceID = MultiOutputAudioService.deviceID(forUID: output.uid) else {
                stop()
                throw EngineError.deviceMissing(output.uid)
            }
            let rate = MultiOutputAudioService.nominalSampleRate(deviceID) ?? clockRate
            let sink = Sink(uid: output.uid, deviceID: deviceID, sampleRate: rate, output: output)
            try startRendering(sink)
            if let procID = sink.procID, AudioDeviceStart(sink.deviceID, procID) == noErr {
                sinks.append(sink)
            } else {
                if let procID = sink.procID { AudioDeviceDestroyIOProcID(sink.deviceID, procID) }
                failed.append(output.uid)
            }
        }
        guard !sinks.isEmpty else {
            stop()
            throw EngineError.coreAudio("device-start", kAudioHardwareNotRunningError)
        }
        self.clockDeviceUID = clockDeviceUID
        return failed
    }

    func update(_ output: Output) {
        guard let sink = sinks.first(where: { $0.uid == output.uid }) else { return }
        sink.gainBits.store(output.gain.bitPattern, ordering: .relaxed)
        let target = Int(output.delayMilliseconds / 1_000 * sink.sampleRate)
        if sink.targetFrames.exchange(target, ordering: .relaxed) != target {
            _ = sink.delayGeneration.wrappingAdd(1, ordering: .releasing)
        }
        sink.channelRole.store(output.channelRole.rawIndex, ordering: .relaxed)
    }

    /// Buffered frames per device and source, for diagnostics.
    func bufferedFrames() -> [String: Int] {
        Dictionary(uniqueKeysWithValues: sinks.map { sink in
            (sink.uid, sink.slots.filter(\.isActive).compactMap { $0.input?.ring.availableFrames }.max() ?? 0)
        })
    }

    func stop() {
        for source in sources.values { source.stop() }
        sources = [:]
        for sink in sinks {
            guard let procID = sink.procID else { continue }
            AudioDeviceStop(sink.deviceID, procID)
            AudioDeviceDestroyIOProcID(sink.deviceID, procID)
        }
        sinks = []
        clockDeviceUID = nil
    }

    deinit { stop() }
}
