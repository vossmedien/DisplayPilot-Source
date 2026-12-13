@preconcurrency import AVFoundation
import Foundation
import RecorderAI
import RecorderCore

struct RecorderAIConnectionTestResult: Equatable, Sendable {
    var evidence: String
    var advertisedCapabilities: Set<String>
}

actor RecorderAIConnectionTester {
    private let transport: URLSessionAIHTTPTransport

    init() {
        transport = URLSessionAIHTTPTransport(
            maximumResponseBytes: 1_048_576,
            timeoutIntervalForRequest: 30,
            timeoutIntervalForResource: 30
        )
    }

    func test(
        configuration: RemoteProviderConfiguration,
        capability: AIProviderCapability,
        secret: String
    ) async throws -> RecorderAIConnectionTestResult {
        try configuration.require(capability)
        let modelPath = "models/" + configuration.model
        let endpoint = try AIEndpointPolicy.endpoint(baseURL: configuration.baseURL, path: modelPath)
        var headers = ["Accept": "application/json"]
        switch configuration.identity.kind {
        case .anthropic:
            headers["x-api-key"] = secret
            headers["anthropic-version"] = "2023-06-01"
        default:
            headers["Authorization"] = "Bearer \(secret)"
        }

        let response = try await transport.send(AIHTTPRequest(
            url: endpoint,
            method: "GET",
            headers: headers,
            body: .none
        ))
        switch response.statusCode {
        case 200..<300: break
        case 401, 403: throw RecorderAIError.authenticationFailed
        case 404: throw RecorderAIError.modelUnavailable
        default: throw RecorderAIError.providerFailure(statusCode: response.statusCode)
        }

        let object = (try? JSONSerialization.jsonObject(with: response.body)) as? [String: Any]
        if let returnedModel = object?["id"] as? String,
           returnedModel.caseInsensitiveCompare(configuration.model) != .orderedSame {
            throw RecorderAIError.modelUnavailable
        }
        let advertised = Self.advertisedCapabilities(object: object, headers: response.headers)
        if configuration.identity.kind == .openAICompatible,
           capability == .transcription,
           !advertised.contains(AIProviderCapability.transcription.rawValue) {
            throw RecorderAIError.undeclaredCapability(
                "Der kompatible Endpoint hat Speech-to-Text nicht nachweisbar angekündigt. Erwartet wird die Capability transcription."
            )
        }
        return RecorderAIConnectionTestResult(
            evidence: advertised.isEmpty ? "authenticated-model-lookup" : "authenticated-model-capabilities",
            advertisedCapabilities: advertised
        )
    }

    private static func advertisedCapabilities(
        object: [String: Any]?,
        headers: [String: String]
    ) -> Set<String> {
        var values = Set<String>()
        if let header = headers["x-displaypilot-capabilities"] {
            values.formUnion(header.split(separator: ",").map {
                $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            })
        }
        if let array = object?["capabilities"] as? [String] {
            values.formUnion(array.map { $0.lowercased() })
        }
        if let dictionary = object?["capabilities"] as? [String: Any] {
            for (key, value) in dictionary where (value as? Bool) == true {
                values.insert(key.lowercased())
            }
        }
        if values.contains("audio-transcription") || values.contains("speech-to-text") {
            values.insert(AIProviderCapability.transcription.rawValue)
        }
        return values
    }
}

actor RecorderAudioChunkExporter {
    private let compositionBuilder = RecorderMediaCompositionBuilder()

    func export(
        document: RecorderProjectDocument,
        bundleURL: URL,
        range: MillisecondRange,
        source: TranscriptionInputSource,
        destination: URL
    ) async throws {
        let media = try await compositionBuilder.build(
            document: document,
            bundleURL: bundleURL,
            purpose: .playback
        )
        let audioTracks = media.composition.tracks(withMediaType: .audio)
        guard !audioTracks.isEmpty else {
            throw RecorderAIError.invalidConfiguration("Das Projekt enthält keine Audiospur.")
        }
        guard !FileManager.default.fileExists(atPath: destination.path) else {
            throw RecorderAIError.invalidConfiguration("Der Audioabschnitt existiert bereits.")
        }
        guard let exporter = AVAssetExportSession(
            asset: media.composition,
            presetName: AVAssetExportPresetAppleM4A
        ) else { throw RecorderAIError.invalidConfiguration("Der Audioexport ist nicht verfügbar.") }
        exporter.timeRange = CMTimeRange(
            start: CMTime(value: range.startMs, timescale: 1_000),
            duration: CMTime(value: range.durationMs, timescale: 1_000)
        )
        exporter.audioMix = try Self.audioMix(
            source: source,
            audioTracks: audioTracks,
            trackIDsByTimelineType: media.trackIDsByTimelineType,
            defaultMix: media.audioMix
        )
        do {
            try await exporter.export(to: destination, as: .m4a)
        } catch {
            try? FileManager.default.removeItem(at: destination)
            throw error
        }
        guard FileManager.default.fileExists(atPath: destination.path),
              (try destination.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0) > 0
        else { throw RecorderAIError.invalidConfiguration("Der Audioabschnitt ist leer.") }
    }

    private static func audioMix(
        source: TranscriptionInputSource,
        audioTracks: [AVAssetTrack],
        trackIDsByTimelineType: [TimelineTrackType: CMPersistentTrackID],
        defaultMix: AVAudioMix?
    ) throws -> AVAudioMix? {
        guard source != .exportMix else { return defaultMix }
        let wanted: TimelineTrackType = source == .microphone ? .microphone : .systemAudio
        guard let wantedTrackID = trackIDsByTimelineType[wanted] else {
            throw RecorderAIError.invalidConfiguration("Die gewählte Audiospur ist nicht mehr verfügbar.")
        }
        let mix = AVMutableAudioMix()
        mix.inputParameters = audioTracks.map { track in
            let parameters = AVMutableAudioMixInputParameters(track: track)
            // AVAsset does not promise that tracks(withMediaType:) preserves
            // the order in which mutable composition tracks were created.
            // Select the requested source through the track ID retained by the
            // composition builder instead of inferring its role by position.
            parameters.setVolume(track.trackID == wantedTrackID ? 1 : 0, at: .zero)
            return parameters
        }
        return mix
    }
}
