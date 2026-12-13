@preconcurrency import AVFoundation
import CoreImage
import Foundation
import ImageIO
import RecorderCore
import UniformTypeIdentifiers

enum RecorderGIFExportError: LocalizedError {
    case destinationUnavailable
    case readerUnavailable
    case frameUnavailable
    case finalizeFailed

    var errorDescription: String? {
        switch self {
        case .destinationUnavailable:
            L10n.string("recorder.gif.error.destination", "Die GIF-Zieldatei konnte nicht vorbereitet werden.")
        case .readerUnavailable:
            L10n.string("recorder.gif.error.reader", "Der ausgewählte Timeline-Bereich konnte nicht gelesen werden.")
        case .frameUnavailable:
            L10n.string("recorder.gif.error.frame", "Ein GIF-Frame konnte nicht verarbeitet werden.")
        case .finalizeFailed:
            L10n.string("recorder.gif.error.finalize", "Das GIF konnte nicht abgeschlossen werden.")
        }
    }
}

actor RecorderGIFExportService {
    private let compositionBuilder = RecorderMediaCompositionBuilder()

    func export(
        document: RecorderProjectDocument,
        bundleURL: URL,
        outputURL: URL,
        plan: RecorderGIFExportPlan,
        progressHandler: @escaping @Sendable (Double) async -> Void
    ) async throws {
        try Task.checkCancellation()
        let rendered = try await compositionBuilder.build(
            document: document,
            bundleURL: bundleURL,
            maximumRenderDimension: CGFloat(plan.settings.width),
            maximumFramesPerSecond: plan.settings.framesPerSecond,
            purpose: .offlineRender
        )
        let videoTracks = rendered.composition.tracks(withMediaType: .video)
        guard !videoTracks.isEmpty else { throw RecorderGIFExportError.readerUnavailable }
        let reader = try AVAssetReader(asset: rendered.composition)
        let output = AVAssetReaderVideoCompositionOutput(
            videoTracks: videoTracks,
            videoSettings: [
                kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
                kCVPixelBufferIOSurfacePropertiesKey as String: [:]
            ]
        )
        output.videoComposition = rendered.videoComposition
        output.alwaysCopiesSampleData = false
        guard reader.canAdd(output) else { throw RecorderGIFExportError.readerUnavailable }
        reader.add(output)
        reader.timeRange = CMTimeRange(
            start: CMTime(value: plan.range.startMs, timescale: 1_000),
            duration: CMTime(value: plan.range.durationMs, timescale: 1_000)
        )

        guard let destination = CGImageDestinationCreateWithURL(
            outputURL as CFURL,
            UTType.gif.identifier as CFString,
            0,
            nil
        ) else { throw RecorderGIFExportError.destinationUnavailable }
        CGImageDestinationSetProperties(destination, [
            kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFLoopCount: 0]
        ] as CFDictionary)

        guard reader.startReading() else {
            throw reader.error ?? RecorderGIFExportError.readerUnavailable
        }
        let imageContext = CIContext(options: [.cacheIntermediates: false])
        let frameDelay = 1.0 / Double(plan.settings.framesPerSecond)
        let frameProperties: CFDictionary = [
            kCGImagePropertyGIFDictionary: [
                kCGImagePropertyGIFDelayTime: frameDelay,
                kCGImagePropertyGIFUnclampedDelayTime: frameDelay
            ],
            kCGImageDestinationLossyCompressionQuality: plan.settings.quality
        ] as CFDictionary

        var writtenFrames = 0
        while let sample = output.copyNextSampleBuffer() {
            do {
                try Task.checkCancellation()
            } catch {
                reader.cancelReading()
                try? FileManager.default.removeItem(at: outputURL)
                throw error
            }
            guard let pixelBuffer = CMSampleBufferGetImageBuffer(sample) else {
                reader.cancelReading()
                throw RecorderGIFExportError.frameUnavailable
            }
            let image = CIImage(cvPixelBuffer: pixelBuffer)
            guard let cgImage = imageContext.createCGImage(image, from: image.extent) else {
                reader.cancelReading()
                throw RecorderGIFExportError.frameUnavailable
            }
            CGImageDestinationAddImage(destination, cgImage, frameProperties)
            writtenFrames += 1
            await progressHandler(min(Double(writtenFrames) / Double(max(plan.frameCount, 1)), 0.98))
        }
        guard reader.status == .completed, writtenFrames > 0 else {
            throw reader.error ?? RecorderGIFExportError.readerUnavailable
        }
        try Task.checkCancellation()
        guard CGImageDestinationFinalize(destination) else {
            throw RecorderGIFExportError.finalizeFailed
        }
        await progressHandler(1)
    }
}
