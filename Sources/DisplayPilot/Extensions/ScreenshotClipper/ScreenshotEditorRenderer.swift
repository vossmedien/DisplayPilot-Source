import CoreGraphics
import CoreImage
import CoreText
import Foundation

enum ScreenshotEditorRendererError: Error, Equatable {
    case invalidCrop
    case outputTooLarge
    case contextCreationFailed
    case filterFailed
    case imageCreationFailed
}

struct ScreenshotEditorRenderer: Sendable {
    static let maximumOutputPixels = 80_000_000

    func render(_ original: CGImage, snapshot: ScreenshotEditorSnapshot) async throws -> CGImage {
        try await Task.detached(priority: .userInitiated) {
            try Self.renderSynchronously(original, snapshot: snapshot)
        }.value
    }

    private static func renderSynchronously(
        _ original: CGImage,
        snapshot: ScreenshotEditorSnapshot
    ) throws -> CGImage {
        let fullWidth = CGFloat(original.width)
        let fullHeight = CGFloat(original.height)
        let crop = snapshot.crop
        let cropPixels = CGRect(
            x: floor(crop.x * fullWidth),
            y: floor(crop.y * fullHeight),
            width: ceil(crop.width * fullWidth),
            height: ceil(crop.height * fullHeight)
        ).intersection(CGRect(x: 0, y: 0, width: fullWidth, height: fullHeight))
        guard cropPixels.width >= 1,
              cropPixels.height >= 1,
              let cropped = original.cropping(to: cropPixels)
        else { throw ScreenshotEditorRendererError.invalidCrop }

        let padding: CGFloat = snapshot.background == .none && !snapshot.addsShadow ? 0 : 36
        let outputWidth = Int(cropPixels.width + padding * 2)
        let outputHeight = Int(cropPixels.height + padding * 2)
        guard outputWidth > 0,
              outputHeight > 0,
              outputWidth <= Self.maximumOutputPixels / outputHeight
        else { throw ScreenshotEditorRendererError.outputTooLarge }

        guard let context = CGContext(
            data: nil,
            width: outputWidth,
            height: outputHeight,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { throw ScreenshotEditorRendererError.contextCreationFailed }
        context.setAllowsAntialiasing(true)
        context.setShouldAntialias(true)

        let outputRect = CGRect(x: 0, y: 0, width: outputWidth, height: outputHeight)
        drawBackground(snapshot.background, in: outputRect, context: context)
        let contentRect = CGRect(
            x: padding,
            y: padding,
            width: cropPixels.width,
            height: cropPixels.height
        )
        context.saveGState()
        if snapshot.addsShadow {
            context.setShadow(offset: CGSize(width: 0, height: -10), blur: 20, color: CGColor(gray: 0, alpha: 0.38))
        }
        context.draw(cropped, in: contentRect)
        context.restoreGState()

        let ciContext = CIContext(options: [.cacheIntermediates: false])
        let baseCI = CIImage(cgImage: cropped)
        var blurredImage: CGImage?
        var pixelatedImage: CGImage?
        let accent = CGColor(red: 1, green: 0.19, blue: 0.27, alpha: 1)
        context.setStrokeColor(accent)
        context.setFillColor(accent)
        let annotationLineWidth = max(3, min(cropPixels.width, cropPixels.height) * 0.006)
        context.setLineWidth(annotationLineWidth)
        context.setLineJoin(.round)
        context.setLineCap(.round)

        for operation in snapshot.operations {
            switch operation {
            case .blur(_, let rect):
                if blurredImage == nil {
                    let filtered = baseCI
                        .clampedToExtent()
                        .applyingFilter("CIGaussianBlur", parameters: [kCIInputRadiusKey: 14])
                        .cropped(to: baseCI.extent)
                    blurredImage = ciContext.createCGImage(filtered, from: baseCI.extent)
                }
                guard let blurredImage else { throw ScreenshotEditorRendererError.filterFailed }
                drawEffect(blurredImage, normalizedRect: rect, crop: crop, contentRect: contentRect, context: context)

            case .pixelate(_, let rect):
                if pixelatedImage == nil {
                    let filtered = baseCI.applyingFilter("CIPixellate", parameters: [kCIInputScaleKey: 18])
                    pixelatedImage = ciContext.createCGImage(filtered, from: baseCI.extent)
                }
                guard let pixelatedImage else { throw ScreenshotEditorRendererError.filterFailed }
                drawEffect(pixelatedImage, normalizedRect: rect, crop: crop, contentRect: contentRect, context: context)

            case .redact(_, let rect):
                if let mapped = mappedRect(rect, crop: crop, contentRect: contentRect) {
                    context.setFillColor(CGColor(gray: 0.01, alpha: 1))
                    context.fill(mapped)
                    context.setFillColor(accent)
                }

            case .rectangle(_, let rect):
                if let mapped = mappedRect(rect, crop: crop, contentRect: contentRect) {
                    context.stroke(mapped)
                }

            case .ellipse(_, let rect):
                if let mapped = mappedRect(rect, crop: crop, contentRect: contentRect) {
                    context.strokeEllipse(in: mapped)
                }

            case .arrow(_, let from, let to):
                guard let start = mappedPoint(from, crop: crop, contentRect: contentRect),
                      let end = mappedPoint(to, crop: crop, contentRect: contentRect) else { continue }
                context.beginPath()
                context.move(to: start)
                context.addLine(to: end)
                context.strokePath()
                context.addPath(arrowHeadPath(from: start, to: end, lineWidth: annotationLineWidth))
                context.strokePath()

            case .freehand(_, let points):
                let mapped = points.compactMap { mappedPoint($0, crop: crop, contentRect: contentRect) }
                guard let first = mapped.first, mapped.count >= 2 else { continue }
                context.beginPath()
                context.move(to: first)
                mapped.dropFirst().forEach { context.addLine(to: $0) }
                context.strokePath()

            case .text(_, let point, let value, let fontSize):
                guard let mapped = mappedPoint(point, crop: crop, contentRect: contentRect) else { continue }
                drawText(
                    value,
                    at: mapped,
                    context: context,
                    accent: accent,
                    fontPixelSize: max(4, CGFloat(fontSize) * fullHeight)
                )
            }
        }

        guard let image = context.makeImage() else { throw ScreenshotEditorRendererError.imageCreationFailed }
        return image
    }
}
