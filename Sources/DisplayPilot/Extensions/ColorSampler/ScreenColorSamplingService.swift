import CoreGraphics
import CoreImage
import Foundation

struct ScreenColorSample: @unchecked Sendable {
    let color: ColorValue
    let previewImage: CGImage
    let globalPoint: CGPoint
    let displayID: CGDirectDisplayID
}

actor ScreenColorSamplingService {
    private let screenCapture: any ExtensionScreenCapturing
    private let context: CIContext
    private let outputColorSpace: CGColorSpace

    init(
        screenCapture: any ExtensionScreenCapturing,
        context: CIContext = CIContext(options: [
            .cacheIntermediates: false,
            .useSoftwareRenderer: false
        ])
    ) {
        self.screenCapture = screenCapture
        self.context = context
        self.outputColorSpace = CGColorSpace(name: CGColorSpace.extendedSRGB) ?? CGColorSpaceCreateDeviceRGB()
    }

    func sample(
        globalPoint: CGPoint,
        displayID: CGDirectDisplayID,
        previewRadius: CGFloat = 9
    ) async throws -> ScreenColorSample {
        try await sample(
            globalPoint: globalPoint,
            displayID: displayID,
            previewRadius: previewRadius,
            usesLiveCapture: false
        )
    }

    func samplePreview(
        globalPoint: CGPoint,
        displayID: CGDirectDisplayID,
        previewRadius: CGFloat = 9
    ) async throws -> ScreenColorSample {
        try await sample(
            globalPoint: globalPoint,
            displayID: displayID,
            previewRadius: previewRadius,
            usesLiveCapture: true
        )
    }

    func endPreviewSession() async {
        guard let liveCapture = screenCapture as? any ExtensionLiveScreenCapturing else { return }
        await liveCapture.endLiveCapture()
    }

    private func sample(
        globalPoint: CGPoint,
        displayID: CGDirectDisplayID,
        previewRadius: CGFloat,
        usesLiveCapture: Bool
    ) async throws -> ScreenColorSample {
        try Task.checkCancellation()
        let displayBounds = CGDisplayBounds(displayID)
        guard displayBounds.contains(globalPoint) else { throw ExtensionScreenCaptureError.invalidRegion }
        let requested = CGRect(
            x: globalPoint.x - previewRadius,
            y: globalPoint.y - previewRadius,
            width: previewRadius * 2 + 1,
            height: previewRadius * 2 + 1
        )
        let capturedRect = requested.intersection(displayBounds)
        let image: CGImage
        if usesLiveCapture,
           let liveCapture = screenCapture as? any ExtensionLiveScreenCapturing {
            image = try await liveCapture.captureLatest(rect: capturedRect, displayID: displayID)
        } else if let colorCapture = screenCapture as? any ExtensionColorScreenCapturing {
            image = try await colorCapture.captureColor(rect: capturedRect, displayID: displayID)
        } else {
            image = try await screenCapture.capture(rect: capturedRect, displayID: displayID)
        }
        try Task.checkCancellation()

        let xRatio = (globalPoint.x - capturedRect.minX) / max(capturedRect.width, 1)
        let yRatioFromTop = (globalPoint.y - capturedRect.minY) / max(capturedRect.height, 1)
        let pixelX = min(max(floor(xRatio * CGFloat(image.width)), 0), CGFloat(image.width - 1))
        let pixelY = min(max(floor((1 - yRatioFromTop) * CGFloat(image.height)), 0), CGFloat(image.height - 1))
        let ciImage = CIImage(cgImage: image)
        var components = [Float](repeating: 0, count: 4)
        components.withUnsafeMutableBytes { bytes in
            guard let address = bytes.baseAddress else { return }
            context.render(
                ciImage,
                toBitmap: address,
                rowBytes: MemoryLayout<Float>.size * 4,
                bounds: CGRect(x: pixelX, y: pixelY, width: 1, height: 1),
                format: .RGBAf,
                colorSpace: outputColorSpace
            )
        }
        let sourceName = image.colorSpace?.name as String? ?? "Unbekannt"
        return ScreenColorSample(
            color: ColorValue(
                red: Double(components[0]),
                green: Double(components[1]),
                blue: Double(components[2]),
                alpha: Double(components[3]),
                sourceColorSpace: sourceName
            ),
            previewImage: image,
            globalPoint: globalPoint,
            displayID: displayID
        )
    }
}
