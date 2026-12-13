@preconcurrency import AVFoundation
import AppKit
import AudioToolbox
import CoreGraphics
import CoreMedia
import Foundation
import ImageIO
import RecorderCore
import RecorderExport
import UniformTypeIdentifiers

enum RecorderExportAdapterError: LocalizedError {
    case destinationExists
    case exporterUnavailable
    case exportFailed
    case invalidOutputCodec
    case missingFastStartMetadata
    case thumbnailFailed
    case archiveToolUnavailable
    case archiveFailed(Int32)
    case archivePlanChanged

    var errorDescription: String? {
        switch self {
        case .destinationExists:
            L10n.string("recorder.export.destinationExists", "Am gewählten Ziel existiert bereits eine Datei.")
        case .exporterUnavailable:
            L10n.string("recorder.export.unavailable", "Für dieses Projekt ist kein passender Medienexport verfügbar.")
        case .exportFailed:
            L10n.string("recorder.export.failed", "Der Medienexport ist fehlgeschlagen.")
        case .invalidOutputCodec:
            L10n.string("recorder.export.codecInvalid", "Der Export entspricht nicht dem gewählten Video-/Audioformat.")
        case .missingFastStartMetadata:
            L10n.string("recorder.export.fastStartMissing", "Der MP4-Export ist nicht für sofortiges Streaming optimiert.")
        case .thumbnailFailed:
            L10n.string("recorder.export.thumbnailFailed", "Ein Vorschaubild konnte nicht erzeugt werden.")
        case .archiveToolUnavailable:
            L10n.string("recorder.export.archiveUnavailable", "Das lokale ZIP-Werkzeug ist nicht verfügbar.")
        case .archiveFailed:
            L10n.string("recorder.export.archiveFailed", "Das portable Videopaket konnte nicht geschrieben werden.")
        case .archivePlanChanged:
            L10n.string("recorder.export.archiveChanged", "Die Paketdateien haben sich während des Exports verändert.")
        }
    }
}

private final class RecorderExportProgressMonitor: @unchecked Sendable {
    private let exporter: AVAssetExportSession
    private let handler: @Sendable (Double) async -> Void

    init(
        exporter: AVAssetExportSession,
        handler: @escaping @Sendable (Double) async -> Void
    ) {
        self.exporter = exporter
        self.handler = handler
    }

    func run() async {
        for await state in exporter.states(updateInterval: 0.1) {
            switch state {
            case .pending, .waiting:
                await handler(0)
            case .exporting(progress: let progress):
                await handler(min(max(progress.fractionCompleted, 0), 1))
            @unknown default:
                break
            }
        }
    }
}

actor RecorderAVExportService {
    private let compositionBuilder = RecorderMediaCompositionBuilder()

    func export(
        document: RecorderProjectDocument,
        bundleURL: URL,
        outputURL: URL,
        format: ExportFormat,
        burnsInCaptions: Bool = false,
        progressHandler: @escaping @Sendable (Double) async -> Void
    ) async throws -> URL {
        let outputURL = outputURL.standardizedFileURL
        guard !FileManager.default.fileExists(atPath: outputURL.path) else {
            throw RecorderExportAdapterError.destinationExists
        }
        let media = try await compositionBuilder.build(
            document: document,
            bundleURL: bundleURL,
            burnsInCaptions: burnsInCaptions,
            purpose: .offlineRender
        )
        let preset: String
        let fileType: AVFileType
        switch format {
        case .mp4H264AAC:
            preset = AVAssetExportPresetHighestQuality
            fileType = .mp4
        case .movHEVCAAC:
            preset = AVAssetExportPresetHEVCHighestQuality
            fileType = .mov
        }
        guard let exporter = AVAssetExportSession(asset: media.composition, presetName: preset) else {
            throw RecorderExportAdapterError.exporterUnavailable
        }
        exporter.videoComposition = media.videoComposition
        exporter.audioMix = media.audioMix
        exporter.shouldOptimizeForNetworkUse = format == .mp4H264AAC
        // AVFoundation exposes states(updateInterval:) specifically for concurrent
        // observation of this export. The wrapper confines the unchecked Sendable
        // boundary to that documented read-only progress channel.
        let progressMonitor = RecorderExportProgressMonitor(
            exporter: exporter,
            handler: progressHandler
        )
        let progressTask = Task { await progressMonitor.run() }
        defer { progressTask.cancel() }
        do {
            try await exporter.export(to: outputURL, as: fileType)
        } catch is CancellationError {
            try? FileManager.default.removeItem(at: outputURL)
            throw CancellationError()
        } catch {
            try? FileManager.default.removeItem(at: outputURL)
            if Task.isCancelled {
                throw CancellationError()
            }
            throw RecorderExportAdapterError.exportFailed
        }
        guard FileManager.default.fileExists(atPath: outputURL.path),
              (try outputURL.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0) > 0
        else {
            try? FileManager.default.removeItem(at: outputURL)
            throw RecorderExportAdapterError.exportFailed
        }
        do {
            try Task.checkCancellation()
            try await validateOutput(outputURL, format: format)
            try Task.checkCancellation()
        } catch {
            try? FileManager.default.removeItem(at: outputURL)
            throw error
        }
        await progressHandler(1)
        return outputURL
    }

    @MainActor
    func previewItem(
        document: RecorderProjectDocument,
        bundleURL: URL
    ) async throws -> AVPlayerItem {
        let media = try await compositionBuilder.build(
            document: document,
            bundleURL: bundleURL,
            purpose: .playback
        )
        let item = AVPlayerItem(asset: media.composition)
        item.videoComposition = media.videoComposition
        item.audioMix = media.audioMix
        return item
    }

    private func validateOutput(_ outputURL: URL, format: ExportFormat) async throws {
        let asset = AVURLAsset(url: outputURL)
        guard let videoTrack = try await asset.loadTracks(withMediaType: .video).first else {
            throw RecorderExportAdapterError.invalidOutputCodec
        }
        let videoSubtypes = try await videoTrack.load(.formatDescriptions).map {
            CMFormatDescriptionGetMediaSubType($0)
        }
        let expectedVideo: FourCharCode = switch format {
        case .mp4H264AAC: kCMVideoCodecType_H264
        case .movHEVCAAC: kCMVideoCodecType_HEVC
        }
        guard videoSubtypes.contains(expectedVideo) else {
            throw RecorderExportAdapterError.invalidOutputCodec
        }
        for audioTrack in try await asset.loadTracks(withMediaType: .audio) {
            let subtypes = try await audioTrack.load(.formatDescriptions).map {
                CMFormatDescriptionGetMediaSubType($0)
            }
            guard subtypes.contains(kAudioFormatMPEG4AAC) else {
                throw RecorderExportAdapterError.invalidOutputCodec
            }
        }
        if format == .mp4H264AAC, !Self.hasFastStartAtomOrder(outputURL) {
            throw RecorderExportAdapterError.missingFastStartMetadata
        }
    }

    private static func hasFastStartAtomOrder(_ fileURL: URL) -> Bool {
        guard let handle = try? FileHandle(forReadingFrom: fileURL) else { return false }
        defer { try? handle.close() }
        let fileSize = (try? handle.seekToEnd()) ?? 0
        var offset: UInt64 = 0
        var moovOffset: UInt64?
        var mediaOffset: UInt64?
        while offset + 8 <= fileSize {
            do {
                try handle.seek(toOffset: offset)
                guard let header = try handle.read(upToCount: 8), header.count == 8 else { return false }
                let size32 = Self.bigEndianUInt32(header.prefix(4))
                let type = String(decoding: header.dropFirst(4).prefix(4), as: UTF8.self)
                var atomSize = UInt64(size32)
                var headerSize: UInt64 = 8
                if size32 == 1 {
                    guard let extended = try handle.read(upToCount: 8), extended.count == 8 else { return false }
                    atomSize = Self.bigEndianUInt64(extended)
                    headerSize = 16
                } else if size32 == 0 {
                    atomSize = fileSize - offset
                }
                guard atomSize >= headerSize, offset + atomSize <= fileSize else { return false }
                if type == "moov" { moovOffset = offset }
                if type == "mdat" { mediaOffset = offset }
                if let moovOffset, let mediaOffset { return moovOffset < mediaOffset }
                offset += atomSize
            } catch {
                return false
            }
        }
        return false
    }

    private static func bigEndianUInt32<S: Sequence>(_ bytes: S) -> UInt32 where S.Element == UInt8 {
        bytes.reduce(0) { ($0 << 8) | UInt32($1) }
    }

    private static func bigEndianUInt64<S: Sequence>(_ bytes: S) -> UInt64 where S.Element == UInt8 {
        bytes.reduce(0) { ($0 << 8) | UInt64($1) }
    }
}
