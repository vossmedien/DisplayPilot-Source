import AppKit
import CoreGraphics
import Darwin
import Foundation

/// Optional direct-distribution capture path for windows that ScreenCaptureKit
/// cannot currently resolve, notably minimized and some off-Space windows.
/// Symbols are resolved at runtime so unsupported macOS releases continue with
/// the public ScreenCaptureKit implementation.
enum WindowSwitcherWindowServerPreviewCapture {
    private typealias ConnectionID = UInt32
    private typealias MainConnectionFunction = @convention(c) () -> ConnectionID
    private typealias CaptureWindowListFunction = @convention(c) (
        ConnectionID,
        UnsafeMutablePointer<UInt32>,
        UInt32,
        UInt32
    ) -> Unmanaged<CFArray>?

    private struct API: @unchecked Sendable {
        let connection: ConnectionID
        let captureWindowList: CaptureWindowListFunction
    }

    private static let api: API? = {
        guard let handle = dlopen(nil, RTLD_NOW),
              let connectionSymbol = firstSymbol(
                  named: ["SLSMainConnectionID", "CGSMainConnectionID"],
                  handle: handle
              ),
              let captureSymbol = firstSymbol(
                  named: ["SLSHWCaptureWindowList", "CGSHWCaptureWindowList"],
                  handle: handle
              )
        else { return nil }

        let connectionFunction = unsafeBitCast(
            connectionSymbol,
            to: MainConnectionFunction.self
        )
        let connection = connectionFunction()
        guard connection != 0 else { return nil }
        return API(
            connection: connection,
            captureWindowList: unsafeBitCast(
                captureSymbol,
                to: CaptureWindowListFunction.self
            )
        )
    }()

    nonisolated static func preview(
        for request: WindowSwitcherPreviewRequest,
        maxPixelSize: CGSize
    ) -> NSImage? {
        guard let api,
              request.windowID > 0,
              WindowSwitcherPreviewWindowResolver.requestStillMatchesRunningProcess(request),
              ownerMatches(request)
        else { return nil }

        var windowID = UInt32(request.windowID)
        // Best-resolution capture + ignore the global clip shape. The latter
        // keeps the last complete surface for minimized/off-Space windows.
        let options = UInt32(1 << 8) | UInt32(1 << 11)
        guard let images = api.captureWindowList(
            api.connection,
            &windowID,
            1,
            options
        )?.takeRetainedValue(),
        CFArrayGetCount(images) > 0,
        let rawValue = CFArrayGetValueAtIndex(images, 0)
        else { return nil }

        let value = unsafeBitCast(rawValue, to: CFTypeRef.self)
        guard CFGetTypeID(value) == CGImage.typeID else { return nil }
        let image = unsafeDowncast(value, to: CGImage.self)
        guard image.width > 1,
              image.height > 1,
              WindowSwitcherPreviewWindowResolver.requestStillMatchesRunningProcess(request),
              ownerMatches(request)
        else { return nil }

        let bounded = boundedBitmapCopy(image, maxPixelSize: maxPixelSize)
        return WindowSwitcherPreviewCaptureService.previewImage(from: bounded)
    }

    nonisolated private static func ownerMatches(
        _ request: WindowSwitcherPreviewRequest
    ) -> Bool {
        guard let windows = CGWindowListCopyWindowInfo(
            [.optionIncludingWindow, .excludeDesktopElements],
            request.windowID
        ) as? [[String: Any]],
        let window = windows.first(where: {
            ($0[kCGWindowNumber as String] as? NSNumber)?.uint32Value == request.windowID
        }),
        let ownerPID = (window[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value
        else { return false }
        return ownerPID == request.processIdentifier
    }

    nonisolated private static func boundedBitmapCopy(
        _ image: CGImage,
        maxPixelSize: CGSize
    ) -> CGImage {
        let sourceWidth = CGFloat(image.width)
        let sourceHeight = CGFloat(image.height)
        guard sourceWidth > 0,
              sourceHeight > 0,
              maxPixelSize.width > 0,
              maxPixelSize.height > 0
        else { return image }
        let scale = min(
            1,
            maxPixelSize.width / sourceWidth,
            maxPixelSize.height / sourceHeight
        )
        guard scale < 0.999 else { return image }
        let width = max(1, Int((sourceWidth * scale).rounded()))
        let height = max(1, Int((sourceHeight * scale).rounded()))
        guard let context = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return image }
        context.interpolationQuality = .high
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        return context.makeImage() ?? image
    }

    nonisolated private static func firstSymbol(
        named names: [String],
        handle: UnsafeMutableRawPointer
    ) -> UnsafeMutableRawPointer? {
        names.lazy.compactMap { dlsym(handle, $0) }.first
    }
}
