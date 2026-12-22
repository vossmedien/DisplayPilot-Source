import CoreGraphics
import Foundation

/// Rows at the top and bottom that do not move while the page scrolls, such as
/// sticky headers and footers. They belong into the result only once.
struct ScrollingScreenshotStickyBands: Equatable, Sendable {
    var top: Int
    var bottom: Int

    private static let sampleWidth = 64
    private static let minimumRows = 8

    static func detect(previous: CGImage, current: CGImage) async -> ScrollingScreenshotStickyBands {
        await Task.detached(priority: .userInitiated) {
            let height = previous.height
            guard current.height == height, current.width == previous.width,
                  let lhs = sample(previous), let rhs = sample(current)
            else { return ScrollingScreenshotStickyBands(top: 0, bottom: 0) }
            func unchanged(_ row: Int) -> Bool {
                let offset = row * sampleWidth
                let difference = (0..<sampleWidth).reduce(0) {
                    $0 + abs(Int(lhs[offset + $1]) - Int(rhs[offset + $1]))
                }
                return difference <= sampleWidth
            }
            // Enough of the frame has to remain to find the overlap in.
            let limit = height * 3 / 10
            let top = (0..<limit).first { !unchanged($0) } ?? limit
            let bottom = (0..<limit).first { !unchanged(height - 1 - $0) } ?? limit
            return ScrollingScreenshotStickyBands(
                top: top >= minimumRows ? top : 0,
                bottom: bottom >= minimumRows ? bottom : 0
            )
        }.value
    }

    /// The scrolling part of a frame.
    func content(of image: CGImage) -> CGImage? {
        rows(of: image, from: top, count: image.height - top - bottom)
    }

    /// Header plus scrolling part, used for the first frame.
    func leadingPart(of image: CGImage) -> CGImage? {
        rows(of: image, from: 0, count: image.height - bottom)
    }

    /// The fixed footer, appended once after the last frame.
    func footer(of image: CGImage) -> CGImage? {
        rows(of: image, from: image.height - bottom, count: bottom)
    }

    private func rows(of image: CGImage, from start: Int, count: Int) -> CGImage? {
        guard count > 0 else { return nil }
        return image.cropping(to: CGRect(x: 0, y: start, width: image.width, height: count))
    }

    private static func sample(_ image: CGImage) -> [UInt8]? {
        var bytes = [UInt8](repeating: 0, count: sampleWidth * image.height)
        let drawn = bytes.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(
                data: buffer.baseAddress,
                width: sampleWidth,
                height: image.height,
                bitsPerComponent: 8,
                bytesPerRow: sampleWidth,
                space: CGColorSpaceCreateDeviceGray(),
                bitmapInfo: CGImageAlphaInfo.none.rawValue
            ) else { return false }
            context.interpolationQuality = .low
            context.draw(image, in: CGRect(x: 0, y: 0, width: sampleWidth, height: image.height))
            return true
        }
        return drawn ? bytes : nil
    }
}
