import Foundation
import RecorderCore

struct RecorderGIFExportPlan: Equatable, Sendable {
    var range: MillisecondRange
    var settings: RecorderGIFSettings
    var outputWidth: Int
    var outputHeight: Int
    var frameCount: Int
    var estimatedByteCount: Int64
    var warnings: [String]

    static func make(
        document: RecorderProjectDocument,
        selection: MillisecondRange?,
        playheadMs: Int64,
        settings inputSettings: RecorderGIFSettings
    ) throws -> Self {
        let settings = inputSettings.normalized()
        let timelineDuration = document.manifest.timeline.durationMs
        guard timelineDuration > 0 else { throw RecorderMediaCompositionError.emptyTimeline }
        let requestedStart = min(max(selection?.startMs ?? playheadMs, 0), max(timelineDuration - 1, 0))
        let requestedEnd = min(max(selection?.endMs ?? timelineDuration, requestedStart + 1), timelineDuration)
        let maximumDurationMs = Int64((settings.maximumDurationSeconds * 1_000).rounded())
        let end = min(requestedEnd, requestedStart + maximumDurationMs)
        let range = try MillisecondRange(startMs: requestedStart, endMs: end)

        let sourceWidth = max(document.manifest.source.sourceWidth, 1)
        let sourceHeight = max(document.manifest.source.sourceHeight, 1)
        let size = RecorderMediaCompositionBuilder.renderSize(
            sourceWidth: sourceWidth, sourceHeight: sourceHeight, maximumWidth: CGFloat(settings.width)
        )
        let outputWidth = Int(size.width)
        let outputHeight = Int(size.height)
        let durationSeconds = Double(range.durationMs) / 1_000
        let frameCount = max(Int(ceil(durationSeconds * Double(settings.framesPerSecond))), 1)
        let bytesPerPixelEstimate = 0.035 + settings.quality * 0.065
        let estimated = Double(outputWidth * outputHeight * frameCount) * bytesPerPixelEstimate + 16_384
        var warnings: [String] = []
        if requestedEnd > end {
            warnings.append(L10n.format(
                "recorder.gif.warning.shortened",
                "Der Bereich wird auf %.1f Sekunden gekürzt.",
                settings.maximumDurationSeconds
            ))
        }
        if settings.width > 1_280 || settings.framesPerSecond > 18 || durationSeconds > 15 {
            warnings.append(L10n.string(
                "recorder.gif.warning.heavy",
                "Die gewählten Werte erzeugen viele Frames. Für kleine Dateien Breite, Bildrate oder Dauer reduzieren."
            ))
        }
        if estimated > 50 * 1_024 * 1_024 {
            warnings.append(L10n.string(
                "recorder.gif.warning.size",
                "Die erwartete Datei ist für ein GIF ungewöhnlich groß; MP4 ist wahrscheinlich geeigneter."
            ))
        }
        return RecorderGIFExportPlan(
            range: range,
            settings: settings,
            outputWidth: outputWidth,
            outputHeight: outputHeight,
            frameCount: frameCount,
            estimatedByteCount: Int64(estimated.rounded()),
            warnings: warnings
        )
    }
}
