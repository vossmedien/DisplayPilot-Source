import CoreAudio
import Foundation
import Synchronization

/// Adds and removes single devices while others keep playing.
extension SynchronizedAudioOutputEngine {
    func openOutputs(_ outputs: [Output], clockDeviceUID: String) -> [String] {
        let fallbackRate = MultiOutputAudioService.deviceID(forUID: clockDeviceUID)
            .flatMap(MultiOutputAudioService.nominalSampleRate) ?? 48_000
        // Reconnected devices and changed sample rates need a new IO proc.
        let stale = sinks.filter { sink in
            MultiOutputAudioService.deviceID(forUID: sink.uid) != sink.deviceID
                || (MultiOutputAudioService.nominalSampleRate(sink.deviceID) ?? sink.sampleRate) != sink.sampleRate
        }
        close(stale)
        var failed: [String] = []
        for output in outputs where !sinks.contains(where: { $0.uid == output.uid }) {
            guard let deviceID = MultiOutputAudioService.deviceID(forUID: output.uid) else {
                failed.append(output.uid)
                continue
            }
            let rate = MultiOutputAudioService.nominalSampleRate(deviceID) ?? fallbackRate
            let sink = Sink(uid: output.uid, deviceID: deviceID, sampleRate: rate, output: output)
            guard (try? startRendering(sink)) != nil, let procID = sink.procID else {
                failed.append(output.uid)
                continue
            }
            guard AudioDeviceStart(sink.deviceID, procID) == noErr else {
                AudioDeviceDestroyIOProcID(sink.deviceID, procID)
                failed.append(output.uid)
                continue
            }
            sinks.append(sink)
        }
        self.clockDeviceUID = clockDeviceUID
        return failed
    }

    /// Call after `setSources` moved every source off the devices to close.
    func closeOutputs(keeping uids: Set<String>) {
        close(sinks.filter { !uids.contains($0.uid) })
    }

    private func close(_ closing: [Sink]) {
        for sink in closing {
            guard let procID = sink.procID else { continue }
            AudioDeviceStop(sink.deviceID, procID)
            AudioDeviceDestroyIOProcID(sink.deviceID, procID)
        }
        sinks.removeAll { sink in closing.contains { $0 === sink } }
    }

    /// The devices a source feeds.
    static func targets(for spec: SourceSpec, in sinks: [Sink]) -> [Sink] {
        sinks.filter { spec.sinkUID == nil || $0.uid == spec.sinkUID }
    }
}
