import AppKit
import CoreGraphics
import CoreText
import Foundation

extension ScreenshotEditorRenderer {
    static func drawBackground(
        _ style: ScreenshotBackgroundStyle,
        in rect: CGRect,
        context: CGContext
    ) {
        switch style {
        case .none:
            context.clear(rect)
        case .light:
            context.setFillColor(CGColor(gray: 0.94, alpha: 1))
            context.fill(rect)
        case .dark:
            context.setFillColor(CGColor(gray: 0.09, alpha: 1))
            context.fill(rect)
        case .accent:
            let colors = [
                CGColor(red: 0.18, green: 0.24, blue: 0.52, alpha: 1),
                CGColor(red: 0.50, green: 0.16, blue: 0.42, alpha: 1)
            ] as CFArray
            if let gradient = CGGradient(
                colorsSpace: CGColorSpaceCreateDeviceRGB(),
                colors: colors,
                locations: [0, 1]
            ) {
                context.drawLinearGradient(
                    gradient,
                    start: CGPoint(x: rect.minX, y: rect.maxY),
                    end: CGPoint(x: rect.maxX, y: rect.minY),
                    options: []
                )
            }
        }
    }

    static func drawEffect(
        _ image: CGImage,
        normalizedRect: ScreenshotNormalizedRect,
        crop: ScreenshotNormalizedRect,
        contentRect: CGRect,
        context: CGContext
    ) {
        guard let mapped = mappedRect(normalizedRect, crop: crop, contentRect: contentRect) else { return }
        context.saveGState()
        context.clip(to: mapped)
        context.draw(image, in: contentRect)
        context.restoreGState()
    }

    static func mappedRect(
        _ rect: ScreenshotNormalizedRect,
        crop: ScreenshotNormalizedRect,
        contentRect: CGRect
    ) -> CGRect? {
        let intersection = CGRect(x: rect.x, y: rect.y, width: rect.width, height: rect.height)
            .intersection(CGRect(x: crop.x, y: crop.y, width: crop.width, height: crop.height))
        guard !intersection.isNull, intersection.width > 0, intersection.height > 0 else { return nil }
        let x = contentRect.minX + (intersection.minX - crop.x) / crop.width * contentRect.width
        let top = (intersection.minY - crop.y) / crop.height * contentRect.height
        let width = intersection.width / crop.width * contentRect.width
        let height = intersection.height / crop.height * contentRect.height
        return CGRect(x: x, y: contentRect.maxY - top - height, width: width, height: height)
    }

    static func mappedPoint(
        _ point: ScreenshotNormalizedPoint,
        crop: ScreenshotNormalizedRect,
        contentRect: CGRect
    ) -> CGPoint? {
        guard point.x >= crop.x,
              point.x <= crop.x + crop.width,
              point.y >= crop.y,
              point.y <= crop.y + crop.height else { return nil }
        return CGPoint(
            x: contentRect.minX + (point.x - crop.x) / crop.width * contentRect.width,
            y: contentRect.maxY - (point.y - crop.y) / crop.height * contentRect.height
        )
    }

    static func arrowHeadPath(
        from start: CGPoint,
        to end: CGPoint,
        lineWidth: CGFloat
    ) -> CGPath {
        let angle = atan2(end.y - start.y, end.x - start.x)
        let length = max(14, lineWidth * 4)
        let left = CGPoint(
            x: end.x - length * cos(angle - .pi / 6),
            y: end.y - length * sin(angle - .pi / 6)
        )
        let right = CGPoint(
            x: end.x - length * cos(angle + .pi / 6),
            y: end.y - length * sin(angle + .pi / 6)
        )
        let path = CGMutablePath()
        path.move(to: end)
        path.addLine(to: left)
        path.move(to: end)
        path.addLine(to: right)
        return path
    }

    static func drawText(
        _ value: String,
        at point: CGPoint,
        context: CGContext,
        accent: CGColor,
        fontPixelSize: CGFloat
    ) {
        let font = NSFont.systemFont(ofSize: fontPixelSize, weight: .bold)
        let attributed = CFAttributedStringCreate(nil, value as CFString, [
            kCTFontAttributeName: font,
            kCTForegroundColorAttributeName: accent
        ] as CFDictionary)!
        let line = CTLineCreateWithAttributedString(attributed)
        context.saveGState()
        context.textPosition = point
        CTLineDraw(line, context)
        context.restoreGState()
    }
}
