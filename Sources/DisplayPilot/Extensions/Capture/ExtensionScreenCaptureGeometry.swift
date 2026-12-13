import CoreGraphics

extension ExtensionScreenCaptureService {
    static func liveCaptureViewport(
        containing requestedRect: CGRect,
        within displayBounds: CGRect,
        side: CGFloat = liveCaptureViewportSide
    ) -> CGRect {
        let width = min(max(side, requestedRect.width), displayBounds.width)
        let height = min(max(side, requestedRect.height), displayBounds.height)
        let minX = min(
            max(floor(requestedRect.midX - width / 2), displayBounds.minX),
            displayBounds.maxX - width
        )
        let minY = min(
            max(floor(requestedRect.midY - height / 2), displayBounds.minY),
            displayBounds.maxY - height
        )
        return CGRect(x: minX, y: minY, width: width, height: height)
    }

    static func liveCaptureCropRect(
        requestedRect: CGRect,
        captureRect: CGRect,
        pixelSize: CGSize
    ) -> CGRect {
        let scaleX = max(pixelSize.width / max(captureRect.width, 1), 1)
        let scaleY = max(pixelSize.height / max(captureRect.height, 1), 1)
        let localX = (requestedRect.minX - captureRect.minX) * scaleX
        let topY = (requestedRect.minY - captureRect.minY) * scaleY
        return CGRect(
            x: floor(localX),
            y: floor(pixelSize.height - topY - requestedRect.height * scaleY),
            width: max(ceil(requestedRect.width * scaleX), 1),
            height: max(ceil(requestedRect.height * scaleY), 1)
        ).intersection(CGRect(origin: .zero, size: pixelSize))
    }
}
