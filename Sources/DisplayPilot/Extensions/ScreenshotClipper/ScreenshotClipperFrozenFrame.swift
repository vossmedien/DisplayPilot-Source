import CoreGraphics

struct ScreenshotClipperFrozenFrame: Sendable {
    let bounds: CGRect
    let image: CGImage

    func crop(_ globalRect: CGRect) throws -> CGImage {
        guard bounds.width > 0, bounds.height > 0,
              !globalRect.isNull, !globalRect.isInfinite,
              globalRect.width > 0, globalRect.height > 0 else {
            throw ScreenSelectionError.invalidSelection
        }
        let clipped = globalRect.intersection(bounds)
        guard !clipped.isNull, !clipped.isEmpty else { throw ScreenSelectionError.invalidSelection }
        let scaleX = CGFloat(image.width) / bounds.width
        let scaleY = CGFloat(image.height) / bounds.height
        let pixelRect = CGRect(
            x: (clipped.minX - bounds.minX) * scaleX,
            y: (clipped.minY - bounds.minY) * scaleY,
            width: clipped.width * scaleX,
            height: clipped.height * scaleY
        )
        guard let cropped = image.cropping(to: pixelRect) else { throw ScreenSelectionError.invalidSelection }
        return cropped
    }
}
