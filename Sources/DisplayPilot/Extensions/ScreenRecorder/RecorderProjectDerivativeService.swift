@preconcurrency import AVFoundation
import Accelerate
import AudioToolbox
import CryptoKit
import Foundation
import RecorderCore

enum RecorderProjectDerivativeError: LocalizedError {
    case unsafeCacheDirectory
    case proxyUnavailable
    case proxyExportFailed
    case waveformUnavailable

    var errorDescription: String? {
        switch self {
        case .unsafeCacheDirectory:
            L10n.string(
                "recorder.derivatives.cacheUnsafe",
                "Der Projektcache ist kein sicherer lokaler Ordner."
            )
        case .proxyUnavailable:
            L10n.string(
                "recorder.derivatives.proxyUnavailable",
                "Für dieses Projekt konnte keine Proxydatei vorbereitet werden."
            )
        case .proxyExportFailed:
            L10n.string(
                "recorder.derivatives.proxyFailed",
                "Die Proxydatei konnte nicht fertiggestellt werden."
            )
        case .waveformUnavailable:
            L10n.string(
                "recorder.derivatives.waveformFailed",
                "Eine Audio-Wellenform konnte nicht erzeugt werden."
            )
        }
    }
}

private final class RecorderProxyExportHandle: @unchecked Sendable {
    let exporter: AVAssetExportSession

    init(exporter: AVAssetExportSession) {
        self.exporter = exporter
    }

    func cancel() {
        exporter.cancelExport()
    }
}

actor RecorderProjectDerivativeService {
    private struct ProxyFingerprintPayload: Encodable {
        var schemaVersion: Int
        var maximumRenderDimension: Int
        var maximumFramesPerSecond: Int
        var source: RecorderSourceDescriptor
        var media: [RecorderMediaReference]
        var timeline: RecorderTimeline
        var cursorEvents: [CursorEvent]
        var zoomKeyframes: [ZoomKeyframe]
    }

    private struct WaveformFingerprintPayload: Encodable {
        var schemaVersion: Int
        var sourceReferenceID: String
        var relativePath: String
        var durationMs: Int64
        var byteCount: Int64
        var preferredSampleIntervalMs: Int64
        var maximumPeakCount: Int
    }

    private static let proxySchemaVersion = 1
    private static let proxyMaximumRenderDimension = 1_280
    private static let proxyMaximumFramesPerSecond = 30
    private static let preferredWaveformIntervalMs: Int64 = 50
    private static let maximumWaveformFileBytes = 8 * 1_024 * 1_024

    private let fileManager: FileManager
    private let compositionBuilder: RecorderMediaCompositionBuilder
    private var proxyGenerationIsActive = false
    private var proxyGenerationWaiters: [CheckedContinuation<Void, Never>] = []

    init(
        fileManager: FileManager = .default,
        compositionBuilder: RecorderMediaCompositionBuilder = RecorderMediaCompositionBuilder()
    ) {
        self.fileManager = fileManager
        self.compositionBuilder = compositionBuilder
    }

    func cachedProxyURL(
        document: RecorderProjectDocument,
        bundleURL: URL
    ) async throws -> URL? {
        try RecorderProjectValidator.validate(document)
        let directory = try cacheDirectory(
            RecorderProjectLayout.proxyDirectory,
            below: bundleURL,
            createIfMissing: false
        )
        guard fileManager.fileExists(atPath: directory.path) else { return nil }
        let fingerprint = try proxyFingerprint(for: document)
        let relativePath = proxyRelativePath(fingerprint: fingerprint)
        let url = try PackagePathPolicy.resolvedURL(for: relativePath, below: bundleURL)
        guard fileManager.fileExists(atPath: url.path) else { return nil }
        guard try await proxyIsValid(
            at: url,
            expectedDurationMs: document.manifest.timeline.durationMs
        ) else {
            try? fileManager.removeItem(at: url)
            return nil
        }
        return url
    }

    func prepareProxy(
        document: RecorderProjectDocument,
        bundleURL: URL
    ) async throws -> URL {
        if let cached = try await cachedProxyURL(document: document, bundleURL: bundleURL) {
            return cached
        }
        await acquireProxyGeneration()
        defer { releaseProxyGeneration() }
        if let cached = try await cachedProxyURL(document: document, bundleURL: bundleURL) {
            return cached
        }
        try Task.checkCancellation()
        let directory = try cacheDirectory(
            RecorderProjectLayout.proxyDirectory,
            below: bundleURL,
            createIfMissing: true
        )
        try cleanupAbandonedProxyStaging(in: directory)
        let fingerprint = try proxyFingerprint(for: document)
        let finalURL = try PackagePathPolicy.resolvedURL(
            for: proxyRelativePath(fingerprint: fingerprint),
            below: bundleURL
        )
        let stagingURL = directory.appendingPathComponent(
            ".proxy-\(UUID().uuidString.lowercased()).mp4",
            isDirectory: false
        )
        defer { try? fileManager.removeItem(at: stagingURL) }

        let media = try await compositionBuilder.build(
            document: document,
            bundleURL: bundleURL,
            maximumRenderDimension: CGFloat(Self.proxyMaximumRenderDimension),
            maximumFramesPerSecond: Self.proxyMaximumFramesPerSecond,
            purpose: .offlineRender
        )
        guard let exporter = AVAssetExportSession(
            asset: media.composition,
            presetName: AVAssetExportPresetMediumQuality
        ) else {
            throw RecorderProjectDerivativeError.proxyUnavailable
        }
        exporter.videoComposition = media.videoComposition
        exporter.audioMix = media.audioMix
        exporter.shouldOptimizeForNetworkUse = true
        let handle = RecorderProxyExportHandle(exporter: exporter)
        do {
            try await withTaskCancellationHandler {
                try await exporter.export(to: stagingURL, as: .mp4)
            } onCancel: {
                handle.cancel()
            }
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            if Task.isCancelled { throw CancellationError() }
            throw RecorderProjectDerivativeError.proxyExportFailed
        }
        try Task.checkCancellation()
        guard try await proxyIsValid(
            at: stagingURL,
            expectedDurationMs: document.manifest.timeline.durationMs
        ) else {
            throw RecorderProjectDerivativeError.proxyExportFailed
        }
        if fileManager.fileExists(atPath: finalURL.path) {
            if try await proxyIsValid(
                at: finalURL,
                expectedDurationMs: document.manifest.timeline.durationMs
            ) {
                try cleanupObsoleteProxies(in: directory, preserving: finalURL.lastPathComponent)
                return finalURL
            }
            try fileManager.removeItem(at: finalURL)
        }
        try fileManager.moveItem(at: stagingURL, to: finalURL)
        try cleanupObsoleteProxies(in: directory, preserving: finalURL.lastPathComponent)
        return finalURL
    }

    func loadOrGenerateWaveforms(
        document: RecorderProjectDocument,
        bundleURL: URL
    ) async throws -> [String: RecorderWaveformEnvelope] {
        try RecorderProjectValidator.validate(document)
        let audioReferences = try audioReferences(in: document)
        let directory = try cacheDirectory(
            RecorderProjectLayout.waveformDirectory,
            below: bundleURL,
            createIfMissing: true
        )
        var result: [String: RecorderWaveformEnvelope] = [:]
        var expectedFileNames = Set<String>()
        for reference in audioReferences {
            try Task.checkCancellation()
            let fileName = try waveformFileName(for: reference)
            expectedFileNames.insert(fileName)
            let fileURL = directory.appendingPathComponent(fileName, isDirectory: false)
            if let cached = try loadWaveform(at: fileURL, reference: reference) {
                result[reference.sourceReferenceID] = cached
                continue
            }
            let generated = try await generateWaveform(reference: reference, bundleURL: bundleURL)
            try writeWaveform(generated, to: fileURL)
            result[reference.sourceReferenceID] = generated
        }
        try cleanupObsoleteWaveforms(in: directory, preserving: expectedFileNames)
        return result
    }

    private func proxyFingerprint(for document: RecorderProjectDocument) throws -> String {
        let payload = ProxyFingerprintPayload(
            schemaVersion: Self.proxySchemaVersion,
            maximumRenderDimension: Self.proxyMaximumRenderDimension,
            maximumFramesPerSecond: Self.proxyMaximumFramesPerSecond,
            source: document.manifest.source,
            media: document.manifest.media.sorted {
                ($0.sourceReferenceID, $0.relativePath) < ($1.sourceReferenceID, $1.relativePath)
            },
            timeline: document.manifest.timeline,
            cursorEvents: document.cursorEvents.sorted {
                ($0.timeMs, $0.id.uuidString) < ($1.timeMs, $1.id.uuidString)
            },
            zoomKeyframes: document.zoomKeyframes.sorted {
                ($0.timeMs, $0.id.uuidString) < ($1.timeMs, $1.id.uuidString)
            }
        )
        return try Self.digest(payload)
    }

    private func proxyRelativePath(fingerprint: String) -> String {
        "\(RecorderProjectLayout.proxyDirectory)/timeline-\(fingerprint).mp4"
    }

    private func waveformFileName(for reference: RecorderMediaReference) throws -> String {
        let payload = WaveformFingerprintPayload(
            schemaVersion: RecorderWaveformEnvelope.currentSchemaVersion,
            sourceReferenceID: reference.sourceReferenceID,
            relativePath: reference.relativePath,
            durationMs: reference.durationMs,
            byteCount: reference.byteCount,
            preferredSampleIntervalMs: Self.preferredWaveformIntervalMs,
            maximumPeakCount: RecorderWaveformEnvelope.maximumPeakCount
        )
        return "source-\(try Self.digest(payload)).json"
    }

    private static func digest<Value: Encodable>(_ value: Value) throws -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        let digest = SHA256.hash(data: try encoder.encode(value))
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    private func audioReferences(
        in document: RecorderProjectDocument
    ) throws -> [RecorderMediaReference] {
        let audioIDs = Set(document.manifest.timeline.tracks
            .filter { $0.type == .systemAudio || $0.type == .microphone }
            .flatMap(\.clips)
            .map(\.sourceReferenceID))
        let byID = Dictionary(
            uniqueKeysWithValues: document.manifest.media.map { ($0.sourceReferenceID, $0) }
        )
        return try audioIDs.sorted().map { sourceID in
            guard let reference = byID[sourceID], reference.mediaType.hasPrefix("audio/") else {
                throw RecorderProjectDerivativeError.waveformUnavailable
            }
            return reference
        }
    }

    private func generateWaveform(
        reference: RecorderMediaReference,
        bundleURL: URL
    ) async throws -> RecorderWaveformEnvelope {
        let sourceURL = try safeRegularFile(
            at: reference.relativePath,
            below: bundleURL,
            expectedByteCount: reference.byteCount
        )

        let intervalMs = Self.waveformInterval(durationMs: reference.durationMs)
        let peakCount = RecorderWaveformEnvelope.peakCount(
            durationMs: reference.durationMs,
            sampleIntervalMs: intervalMs
        )
        guard peakCount > 0, peakCount <= RecorderWaveformEnvelope.maximumPeakCount else {
            throw RecorderProjectDerivativeError.waveformUnavailable
        }
        var peaks = [Float](repeating: 0, count: peakCount)
        let asset = AVURLAsset(url: sourceURL)
        guard let track = try await asset.loadTracks(withMediaType: .audio).first else {
            throw RecorderProjectDerivativeError.waveformUnavailable
        }
        let reader = try AVAssetReader(asset: asset)
        let output = AVAssetReaderTrackOutput(
            track: track,
            outputSettings: [
                AVFormatIDKey: NSNumber(value: kAudioFormatLinearPCM),
                AVLinearPCMIsFloatKey: true,
                AVLinearPCMBitDepthKey: 32,
                AVLinearPCMIsBigEndianKey: false,
                AVLinearPCMIsNonInterleaved: false
            ]
        )
        output.alwaysCopiesSampleData = false
        guard reader.canAdd(output) else {
            throw RecorderProjectDerivativeError.waveformUnavailable
        }
        reader.add(output)
        reader.timeRange = CMTimeRange(
            start: .zero,
            duration: CMTime(value: reference.durationMs, timescale: 1_000)
        )
        guard reader.startReading() else {
            throw RecorderProjectDerivativeError.waveformUnavailable
        }
        defer {
            if reader.status == .reading { reader.cancelReading() }
        }

        while let sampleBuffer = output.copyNextSampleBuffer() {
            if Task.isCancelled {
                reader.cancelReading()
                throw CancellationError()
            }
            guard let blockBuffer = CMSampleBufferGetDataBuffer(sampleBuffer) else { continue }
            let peak = try Self.maximumMagnitude(in: blockBuffer)
            let startSeconds = CMTimeGetSeconds(CMSampleBufferGetPresentationTimeStamp(sampleBuffer))
            guard startSeconds.isFinite else { continue }
            let sampleDuration = Self.sampleDurationSeconds(sampleBuffer)
            let startMs = max(Int64((startSeconds * 1_000).rounded(.down)), 0)
            let endMs = max(
                Int64(((startSeconds + max(sampleDuration, 0)) * 1_000).rounded(.up)),
                startMs
            )
            let firstIndex = min(Int(startMs / intervalMs), peakCount - 1)
            let lastIndex = min(Int(endMs / intervalMs), peakCount - 1)
            guard firstIndex >= 0, lastIndex >= firstIndex else { continue }
            for index in firstIndex ... lastIndex {
                peaks[index] = max(peaks[index], peak)
            }
        }
        guard reader.status == .completed else {
            if Task.isCancelled || reader.status == .cancelled { throw CancellationError() }
            throw RecorderProjectDerivativeError.waveformUnavailable
        }
        return RecorderWaveformEnvelope(
            sourceReferenceID: reference.sourceReferenceID,
            sourceRelativePath: reference.relativePath,
            sourceDurationMs: reference.durationMs,
            sourceByteCount: reference.byteCount,
            sampleIntervalMs: intervalMs,
            peakAmplitudes: peaks
        )
    }

    private static func waveformInterval(durationMs: Int64) -> Int64 {
        let adaptive = durationMs / Int64(RecorderWaveformEnvelope.maximumPeakCount)
            + (durationMs % Int64(RecorderWaveformEnvelope.maximumPeakCount) == 0 ? 0 : 1)
        return max(preferredWaveformIntervalMs, adaptive)
    }

    private static func maximumMagnitude(in blockBuffer: CMBlockBuffer) throws -> Float {
        let byteCount = CMBlockBufferGetDataLength(blockBuffer)
        guard byteCount > 0, byteCount.isMultiple(of: MemoryLayout<Float>.size) else {
            return 0
        }
        var lengthAtOffset = 0
        var totalLength = 0
        var pointer: UnsafeMutablePointer<Int8>?
        let status = CMBlockBufferGetDataPointer(
            blockBuffer,
            atOffset: 0,
            lengthAtOffsetOut: &lengthAtOffset,
            totalLengthOut: &totalLength,
            dataPointerOut: &pointer
        )
        guard status == kCMBlockBufferNoErr,
              totalLength == byteCount,
              let pointer
        else { throw RecorderProjectDerivativeError.waveformUnavailable }
        var peak: Float = 0
        pointer.withMemoryRebound(
            to: Float.self,
            capacity: byteCount / MemoryLayout<Float>.size
        ) { samples in
            vDSP_maxmgv(
                samples,
                1,
                &peak,
                vDSP_Length(byteCount / MemoryLayout<Float>.size)
            )
        }
        return min(max(peak.isFinite ? peak : 0, 0), 1)
    }

    private static func sampleDurationSeconds(_ sampleBuffer: CMSampleBuffer) -> Double {
        let explicit = CMTimeGetSeconds(CMSampleBufferGetDuration(sampleBuffer))
        if explicit.isFinite, explicit > 0 { return explicit }
        guard let format = CMSampleBufferGetFormatDescription(sampleBuffer),
              let description = CMAudioFormatDescriptionGetStreamBasicDescription(format),
              description.pointee.mSampleRate > 0
        else { return 0 }
        return Double(CMSampleBufferGetNumSamples(sampleBuffer)) / description.pointee.mSampleRate
    }

    private func loadWaveform(
        at url: URL,
        reference: RecorderMediaReference
    ) throws -> RecorderWaveformEnvelope? {
        guard fileManager.fileExists(atPath: url.path) else { return nil }
        let values = try url.resourceValues(forKeys: [
            .isRegularFileKey,
            .isSymbolicLinkKey,
            .fileSizeKey
        ])
        guard values.isRegularFile == true,
              values.isSymbolicLink != true,
              let fileSize = values.fileSize,
              fileSize > 0,
              fileSize <= Self.maximumWaveformFileBytes
        else {
            try? fileManager.removeItem(at: url)
            return nil
        }
        let envelope: RecorderWaveformEnvelope
        do {
            envelope = try JSONDecoder().decode(
                RecorderWaveformEnvelope.self,
                from: Data(contentsOf: url, options: .mappedIfSafe)
            )
        } catch {
            try? fileManager.removeItem(at: url)
            return nil
        }
        guard envelope.isValid(for: reference) else {
            try? fileManager.removeItem(at: url)
            return nil
        }
        return envelope
    }

    private func writeWaveform(_ envelope: RecorderWaveformEnvelope, to url: URL) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        try encoder.encode(envelope).write(
            to: url,
            options: [.atomic, .completeFileProtectionUnlessOpen]
        )
    }

    private func proxyIsValid(at url: URL, expectedDurationMs: Int64) async throws -> Bool {
        let values = try url.resourceValues(forKeys: [
            .isRegularFileKey,
            .isSymbolicLinkKey,
            .fileSizeKey
        ])
        guard values.isRegularFile == true,
              values.isSymbolicLink != true,
              (values.fileSize ?? 0) > 0
        else { return false }
        let asset = AVURLAsset(url: url)
        let tracks = try await asset.loadTracks(withMediaType: .video)
        let seconds = CMTimeGetSeconds(try await asset.load(.duration))
        guard !tracks.isEmpty, seconds.isFinite, seconds > 0 else { return false }
        let expectedSeconds = Double(expectedDurationMs) / 1_000
        return abs(seconds - expectedSeconds) <= max(0.25, expectedSeconds * 0.002)
    }

    private func cacheDirectory(
        _ relativePath: String,
        below bundleURL: URL,
        createIfMissing: Bool
    ) throws -> URL {
        guard bundleURL.pathExtension.lowercased() == RecorderProjectLayout.bundleExtension else {
            throw RecorderProjectDerivativeError.unsafeCacheDirectory
        }
        let rootValues = try bundleURL.resourceValues(forKeys: [
            .isDirectoryKey,
            .isSymbolicLinkKey
        ])
        guard rootValues.isDirectory == true, rootValues.isSymbolicLink != true else {
            throw RecorderProjectDerivativeError.unsafeCacheDirectory
        }
        let directory = try PackagePathPolicy.resolvedURL(for: relativePath, below: bundleURL)
        if !fileManager.fileExists(atPath: directory.path) {
            guard createIfMissing else { return directory }
            try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
        }
        let values = try directory.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
        guard values.isDirectory == true, values.isSymbolicLink != true else {
            throw RecorderProjectDerivativeError.unsafeCacheDirectory
        }
        return directory
    }

    private func safeRegularFile(
        at relativePath: String,
        below bundleURL: URL,
        expectedByteCount: Int64
    ) throws -> URL {
        let resolved = try PackagePathPolicy.resolvedURL(for: relativePath, below: bundleURL)
        var cursor = bundleURL.standardizedFileURL
        let components = relativePath.split(separator: "/").map(String.init)
        for (index, component) in components.enumerated() {
            cursor.appendPathComponent(component, isDirectory: index < components.count - 1)
            let values = try cursor.resourceValues(forKeys: [
                .isDirectoryKey,
                .isRegularFileKey,
                .isSymbolicLinkKey,
                .fileSizeKey
            ])
            guard values.isSymbolicLink != true else {
                throw RecorderProjectDerivativeError.waveformUnavailable
            }
            if index < components.count - 1 {
                guard values.isDirectory == true else {
                    throw RecorderProjectDerivativeError.waveformUnavailable
                }
            } else {
                guard values.isRegularFile == true,
                      Int64(values.fileSize ?? -1) == expectedByteCount
                else { throw RecorderProjectDerivativeError.waveformUnavailable }
            }
        }
        return resolved
    }

    private func cleanupObsoleteProxies(in directory: URL, preserving fileName: String) throws {
        for url in try fileManager.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: [.isRegularFileKey, .isSymbolicLinkKey],
            options: [.skipsHiddenFiles]
        ) where url.lastPathComponent != fileName
            && url.lastPathComponent.hasPrefix("timeline-")
            && url.pathExtension.lowercased() == "mp4" {
            try fileManager.removeItem(at: url)
        }
    }

    private func cleanupAbandonedProxyStaging(in directory: URL) throws {
        for url in try fileManager.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: [.isRegularFileKey, .isSymbolicLinkKey]
        ) where url.lastPathComponent.hasPrefix(".proxy-")
            && url.pathExtension.lowercased() == "mp4" {
            try fileManager.removeItem(at: url)
        }
    }

    private func acquireProxyGeneration() async {
        if !proxyGenerationIsActive {
            proxyGenerationIsActive = true
            return
        }
        await withCheckedContinuation { continuation in
            proxyGenerationWaiters.append(continuation)
        }
    }

    private func releaseProxyGeneration() {
        guard !proxyGenerationWaiters.isEmpty else {
            proxyGenerationIsActive = false
            return
        }
        proxyGenerationWaiters.removeFirst().resume()
    }

    private func cleanupObsoleteWaveforms(
        in directory: URL,
        preserving fileNames: Set<String>
    ) throws {
        for url in try fileManager.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: [.isRegularFileKey, .isSymbolicLinkKey],
            options: [.skipsHiddenFiles]
        ) where !fileNames.contains(url.lastPathComponent)
            && url.lastPathComponent.hasPrefix("source-")
            && url.pathExtension.lowercased() == "json" {
            try fileManager.removeItem(at: url)
        }
    }
}
