import CoreGraphics
import ScreenCaptureKit

enum WindowSwitcherPreviewCaptureConfiguration {
    nonisolated static func make(
        maxPixelSize: CGSize,
        sourceFrame: CGRect?
    ) -> SCStreamConfiguration {
        let outputSize = WindowSwitcherPreviewRequest.capturePixelSize(
            sourceFrame: sourceFrame,
            maxPixelSize: maxPixelSize
        )
        let configuration = SCStreamConfiguration()
        configuration.width = max(16, Int(outputSize.width.rounded(.up)))
        configuration.height = max(16, Int(outputSize.height.rounded(.up)))
        configuration.scalesToFit = true
        configuration.preservesAspectRatio = false
        configuration.ignoreShadowsSingleWindow = true
        configuration.showsCursor = false
        configuration.capturesAudio = false
        return configuration
    }
}

enum WindowSwitcherPreviewImageProcessor {
    nonisolated static func croppingTransparentMargins(
        from image: CGImage
    ) -> CGImage {
        let width = image.width
        let height = image.height
        guard width > 2, height > 0 else { return image }

        let bytesPerPixel = 4
        let bytesPerRow = width * bytesPerPixel
        var pixels = [UInt8](repeating: 0, count: bytesPerRow * height)
        let rendered = pixels.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(
                data: buffer.baseAddress,
                width: width,
                height: height,
                bitsPerComponent: 8,
                bytesPerRow: bytesPerRow,
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue |
                    CGBitmapInfo.byteOrder32Big.rawValue
            ) else { return false }
            context.setBlendMode(.copy)
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        guard rendered else { return image }

        let alphaThreshold: UInt8 = 8
        let minimumColumnContentPixels = max(1, height / 200)
        func columnContainsContent(_ x: Int) -> Bool {
            var contentPixels = 0
            for y in 0..<height {
                let alphaIndex = y * bytesPerRow + x * bytesPerPixel + 3
                if pixels[alphaIndex] > alphaThreshold {
                    contentPixels += 1
                    if contentPixels >= minimumColumnContentPixels { return true }
                }
            }
            return false
        }

        let minimumRowContentPixels = max(1, width / 200)
        func rowContainsContent(_ y: Int) -> Bool {
            var contentPixels = 0
            for x in 0..<width {
                let alphaIndex = y * bytesPerRow + x * bytesPerPixel + 3
                if pixels[alphaIndex] > alphaThreshold {
                    contentPixels += 1
                    if contentPixels >= minimumRowContentPixels { return true }
                }
            }
            return false
        }

        guard let firstContentX = (0..<width).first(where: columnContainsContent),
              let lastContentX = (0..<width).reversed().first(where: columnContainsContent),
              let firstContentY = (0..<height).first(where: rowContainsContent),
              let lastContentY = (0..<height).reversed().first(where: rowContainsContent),
              lastContentX >= firstContentX,
              lastContentY >= firstContentY
        else { return image }

        let croppedWidth = lastContentX - firstContentX + 1
        let croppedHeight = lastContentY - firstContentY + 1
        guard croppedWidth >= 16,
              croppedHeight >= 16,
              croppedWidth < width || croppedHeight < height,
              let cropped = image.cropping(
                  to: CGRect(
                      x: firstContentX,
                      y: firstContentY,
                      width: croppedWidth,
                      height: croppedHeight
                  )
              )
        else { return image }
        return cropped
    }
}
