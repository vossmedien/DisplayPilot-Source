import Foundation

extension MultiOutputAudioStore {
    struct PersistedState: Codable, Equatable {
        var selectedUIDs: [String] = []
        /// Measured or reported total latency per device, in milliseconds.
        var latencyMillisecondsByUID: [String: Double] = [:]
        /// Manual fine-tuning on top of the automatic alignment.
        var trimMillisecondsByUID: [String: Double] = [:]
        /// Per-device volume share, 0...1.
        var gainByUID: [String: Double] = [:]
        /// Which part of the stereo mix each device plays.
        var channelRoleByUID: [String: AudioChannelRole] = [:]
        /// Hardware volume of each device before playing together; restored afterwards.
        var previousHardwareVolumeByUID: [String: Double] = [:]
        /// A TV's own (webOS) volume before a calibration raised it; kept until restored.
        var previousExternalVolumeByUID: [String: Double] = [:]
        /// What the calibration last set on a raised TV, to notice a later user change.
        var raisedExternalVolumeByUID: [String: Double] = [:]
        var masterGain: Double = 1
        var isMasterMuted = false
        /// Devices that were muted before playing together; muted again afterwards.
        var unmutedUIDs: [String] = []
        var usesMeasuredLatency = false
        /// Default output saved by the former aggregate-based implementation.
        var previousDefaultOutputUID: String?

        init() {}

        /// Tolerates older saves that lack newer fields.
        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            selectedUIDs = try container.decodeIfPresent([String].self, forKey: .selectedUIDs) ?? []
            latencyMillisecondsByUID = try container.decodeIfPresent([String: Double].self, forKey: .latencyMillisecondsByUID) ?? [:]
            trimMillisecondsByUID = try container.decodeIfPresent([String: Double].self, forKey: .trimMillisecondsByUID) ?? [:]
            gainByUID = try container.decodeIfPresent([String: Double].self, forKey: .gainByUID) ?? [:]
            channelRoleByUID = try container.decodeIfPresent(
                [String: AudioChannelRole].self, forKey: .channelRoleByUID
            ) ?? [:]
            previousHardwareVolumeByUID = try container.decodeIfPresent(
                [String: Double].self, forKey: .previousHardwareVolumeByUID
            ) ?? [:]
            previousExternalVolumeByUID = try container.decodeIfPresent(
                [String: Double].self, forKey: .previousExternalVolumeByUID
            ) ?? [:]
            raisedExternalVolumeByUID = try container.decodeIfPresent(
                [String: Double].self, forKey: .raisedExternalVolumeByUID
            ) ?? [:]
            masterGain = try container.decodeIfPresent(Double.self, forKey: .masterGain) ?? 1
            isMasterMuted = try container.decodeIfPresent(Bool.self, forKey: .isMasterMuted) ?? false
            unmutedUIDs = try container.decodeIfPresent([String].self, forKey: .unmutedUIDs) ?? []
            usesMeasuredLatency = try container.decodeIfPresent(Bool.self, forKey: .usesMeasuredLatency) ?? false
            previousDefaultOutputUID = try container.decodeIfPresent(String.self, forKey: .previousDefaultOutputUID)
        }
    }
}
