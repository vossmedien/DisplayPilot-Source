import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

struct ProjectAssetImageInspection: Sendable {
    var pixelSize: ProjectAssetPixelSize
    var hasAlpha: Bool
}

struct ProjectAssetImageEncoder: Sendable {
    func recognizes(url: URL) -> Bool { CGImageSourceCreateWithURL(url as CFURL, nil) != nil }

    func inspect(url: URL, limits: ProjectAssetLimits) throws -> ProjectAssetImageInspection {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              CGImageSourceGetCount(source) == 1,
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = integer(properties[kCGImagePropertyPixelWidth]),
              let height = integer(properties[kCGImagePropertyPixelHeight]),
              width > 0, height > 0 else {
            throw ProjectAssetError.unsupportedImage
        }
        guard width <= limits.maximumWebPixels, height <= limits.maximumWebPixels / width else {
            throw ProjectAssetError.imageTooLarge
        }
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceThumbnailMaxPixelSize: 1,
            kCGImageSourceShouldCacheImmediately: false
        ] as CFDictionary) else { throw ProjectAssetError.unsupportedImage }
        return ProjectAssetImageInspection(
            pixelSize: ProjectAssetPixelSize(width: width, height: height),
            hasAlpha: image.hasAlpha
        )
    }

    func encode(
        sourceURL: URL,
        options: ProjectAssetWebImageOptions,
        limits: ProjectAssetLimits
    ) throws -> (data: Data, format: ProjectAssetOutputFormat, inspection: ProjectAssetImageInspection) {
        let inspection = try inspect(url: sourceURL, limits: limits)
        let format = try outputFormat(for: options, inspection: inspection)
        guard let source = CGImageSourceCreateWithURL(sourceURL as CFURL, nil) else {
            throw ProjectAssetError.unsupportedImage
        }
        let thumbnailOptions: CFDictionary = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: options.maximumPixelDimension,
            kCGImageSourceShouldCacheImmediately: true
        ] as CFDictionary
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, thumbnailOptions) else {
            throw ProjectAssetError.unsupportedImage
        }
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(
            data, typeIdentifier(for: format), 1, nil
        ) else { throw ProjectAssetError.encodingFailed }
        var properties = options.stripMetadata
            ? [CFString: Any]()
            : (CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any] ?? [:])
        properties[kCGImagePropertyOrientation] = 1
        if format == .jpeg { properties[kCGImageDestinationLossyCompressionQuality] = options.jpegQuality }
        CGImageDestinationAddImage(destination, image, properties as CFDictionary)
        guard CGImageDestinationFinalize(destination), data.length <= limits.maximumWebOutputBytes else {
            throw ProjectAssetError.encodingFailed
        }
        return (data as Data, format, inspection)
    }

    func outputFormat(
        for options: ProjectAssetWebImageOptions,
        inspection: ProjectAssetImageInspection
    ) throws -> ProjectAssetOutputFormat {
        guard (64...4_096).contains(options.maximumPixelDimension),
              (0.5...0.95).contains(options.jpegQuality) else { throw ProjectAssetError.unsupportedImage }
        return try outputFormat(for: options.format, hasAlpha: inspection.hasAlpha)
    }

    private func outputFormat(for requested: ProjectAssetWebImageFormat, hasAlpha: Bool) throws -> ProjectAssetOutputFormat {
        let format: ProjectAssetOutputFormat
        switch requested {
        case .automatic: format = hasAlpha ? .png : .jpeg
        case .png: format = .png
        case .jpeg:
            guard !hasAlpha else { throw ProjectAssetError.jpegCannotRepresentTransparency }
            format = .jpeg
        }
        return format
    }

    private func typeIdentifier(for format: ProjectAssetOutputFormat) -> CFString {
        format == .png ? UTType.png.identifier as CFString : UTType.jpeg.identifier as CFString
    }

    private func integer(_ value: Any?) -> Int? {
        if let number = value as? NSNumber { return number.intValue }
        return value as? Int
    }
}

private extension CGImage {
    var hasAlpha: Bool {
        switch alphaInfo {
        case .first, .last, .premultipliedFirst, .premultipliedLast: true
        case .none, .noneSkipFirst, .noneSkipLast, .alphaOnly: false
        @unknown default: true
        }
    }
}
