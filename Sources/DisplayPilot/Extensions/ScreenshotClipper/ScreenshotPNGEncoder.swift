import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

enum ScreenshotPNGEncoderError: LocalizedError {
    case encodingFailed
    case outputTooLarge

    var errorDescription: String? {
        switch self {
        case .encodingFailed:
            L10n.string("extension.screenshotClipper.error.encoding", "Der Screenshot konnte nicht als PNG codiert werden.")
        case .outputTooLarge:
            L10n.string("extension.screenshotClipper.error.size", "Der Screenshot ist für den Zwischenablageverlauf zu groß.")
        }
    }
}
struct ScreenshotPNGEncoder: Sendable {
    static let maximumEncodedBytes = 64 * 1_024 * 1_024

    func encode(_ image: CGImage) async throws -> Data {
        try await Task.detached(priority: .userInitiated) {
            let data = NSMutableData()
            guard let destination = CGImageDestinationCreateWithData(
                data,
                UTType.png.identifier as CFString,
                1,
                nil
            ) else { throw ScreenshotPNGEncoderError.encodingFailed }
            CGImageDestinationAddImage(destination, image, [
                kCGImagePropertyHasAlpha: image.alphaInfo != .none
            ] as CFDictionary)
            guard CGImageDestinationFinalize(destination) else {
                throw ScreenshotPNGEncoderError.encodingFailed
            }
            guard data.length <= Self.maximumEncodedBytes else {
                throw ScreenshotPNGEncoderError.outputTooLarge
            }
            return data as Data
        }.value
    }
}
