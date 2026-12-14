@preconcurrency import AVFoundation
import AppKit
import CoreMedia
import Foundation
import QuartzCore
import RecorderCore

extension RecorderMediaCompositionBuilder {
    static func renderSize(
        sourceWidth: Int,
        sourceHeight: Int,
        maximumDimension: CGFloat? = nil,
        maximumWidth: CGFloat? = nil
    ) -> CGSize {
        var width = CGFloat(max(sourceWidth, 2))
        var height = CGFloat(max(sourceHeight, 2))
        if let maximumWidth, maximumWidth >= 2, width > maximumWidth {
            height *= maximumWidth / width
            width = maximumWidth
        }
        if let maximumDimension,
           maximumDimension >= 2,
           max(width, height) > maximumDimension {
            let scale = maximumDimension / max(width, height)
            width *= scale
            height *= scale
        }
        let evenWidth = max(Int(width.rounded(.down)), 2)
        let evenHeight = max(Int(height.rounded(.down)), 2)
        return CGSize(
            width: evenWidth - evenWidth % 2,
            height: evenHeight - evenHeight % 2
        )
    }

    static func aspectFillTransform(
        naturalSize: CGSize,
        preferredTransform: CGAffineTransform,
        renderSize: CGSize
    ) -> CGAffineTransform {
        let transformed = CGRect(origin: .zero, size: naturalSize)
            .applying(preferredTransform)
            .standardized
        let sourceWidth = max(transformed.width, 1)
        let sourceHeight = max(transformed.height, 1)
        let scale = max(renderSize.width / sourceWidth, renderSize.height / sourceHeight)
        let translated = preferredTransform.translatedBy(
            x: -transformed.minX,
            y: -transformed.minY
        )
        let scaled = translated.scaledBy(x: scale, y: scale)
        let outputWidth = sourceWidth * scale
        let outputHeight = sourceHeight * scale
        return scaled.translatedBy(
            x: (renderSize.width - outputWidth) / (2 * scale),
            y: (renderSize.height - outputHeight) / (2 * scale)
        )
    }

    static func zoomTransform(
        naturalSize: CGSize,
        preferredTransform: CGAffineTransform,
        renderSize: CGSize,
        scale: Double,
        focusX: Double,
        focusY: Double
    ) -> CGAffineTransform {
        let base = aspectFillTransform(
            naturalSize: naturalSize,
            preferredTransform: preferredTransform,
            renderSize: renderSize
        )
        let zoom = CGFloat(min(max(scale, 1), 8))
        let x = CGFloat(min(max(focusX, 0), 1)) * renderSize.width
        let y = CGFloat(min(max(focusY, 0), 1)) * renderSize.height
        return base
            .translatedBy(x: x / max(base.a, 0.001), y: y / max(base.d, 0.001))
            .scaledBy(x: zoom, y: zoom)
            .translatedBy(x: -x / max(base.a, 0.001), y: -y / max(base.d, 0.001))
    }

    nonisolated static func webcamCropRectangle(
        _ settings: TimelineTransform,
        naturalSize: CGSize
    ) -> CGRect {
        let width = max(naturalSize.width, 1)
        let height = max(naturalSize.height, 1)
        return CGRect(
            x: width * CGFloat(settings.cropLeading),
            y: height * CGFloat(settings.cropTop),
            width: width * CGFloat(1 - settings.cropLeading - settings.cropTrailing),
            height: height * CGFloat(1 - settings.cropTop - settings.cropBottom)
        )
    }

    static func webcamTransform(
        _ settings: TimelineTransform,
        naturalSize: CGSize,
        preferredTransform: CGAffineTransform,
        renderSize: CGSize
    ) -> CGAffineTransform {
        let sourceCrop = webcamCropRectangle(settings, naturalSize: naturalSize)
        let transformed = sourceCrop
            .applying(preferredTransform)
            .standardized
        let desiredWidth = renderSize.width * 0.22 * CGFloat(min(max(settings.scale, 0.2), 3))
        let scale = desiredWidth / max(transformed.width, 1)
        let desiredHeight = transformed.height * scale
        let centerX = renderSize.width * CGFloat(min(max(settings.positionX, 0), 1))
        let centerY = renderSize.height * CGFloat(min(max(settings.positionY, 0), 1))
        let normalized = preferredTransform.translatedBy(x: -transformed.minX, y: -transformed.minY)
        return normalized
            .scaledBy(x: scale, y: scale)
            .translatedBy(
                x: (centerX - desiredWidth / 2) / max(scale, 0.001),
                y: (centerY - desiredHeight / 2) / max(scale, 0.001)
            )
    }

    static func linearGain(_ decibels: Double) -> Float {
        guard decibels > -96 else { return 0 }
        return Float(min(max(pow(10, decibels / 20), 0), 4))
    }

    static func time(_ milliseconds: Int64) -> CMTime {
        CMTime(value: milliseconds, timescale: 1_000)
    }

    static func clipOrder(_ lhs: TimelineClip, _ rhs: TimelineClip) -> Bool {
        (lhs.projectStartMs, lhs.id.uuidString) < (rhs.projectStartMs, rhs.id.uuidString)
    }
}
