import Darwin
import Foundation
import ImageIO

actor ImageWorkflowFileReader {
    static let shared = ImageWorkflowFileReader()
    private let maximumBytes = 80 * 1_024 * 1_024
    private let maximumPixels = 48_000_000

    func read(_ url: URL) throws -> ImageOriginalArtifact {
        try Task.checkCancellation()
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        let descriptor = open(url.path, O_RDONLY | O_NOFOLLOW)
        guard descriptor >= 0 else { throw ProjectAssetError.sourceUnavailable }
        let handle = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
        defer { try? handle.close() }
        var status = stat()
        guard fstat(descriptor, &status) == 0, (status.st_mode & mode_t(S_IFMT)) == mode_t(S_IFREG),
              status.st_size > 0, status.st_size <= maximumBytes else { throw ProjectAssetError.inputTooLarge }
        let data = try handle.read(upToCount: maximumBytes + 1) ?? Data()
        guard data.count == status.st_size else { throw ProjectAssetError.sourceUnavailable }
        return try decode(data)
    }

    func decode(_ data: Data) throws -> ImageOriginalArtifact {
        try Task.checkCancellation()
        guard !data.isEmpty, data.count <= maximumBytes,
              let source = CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary),
              CGImageSourceGetCount(source) == 1, let type = CGImageSourceGetType(source),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = (properties[kCGImagePropertyPixelWidth] as? NSNumber)?.intValue,
              let height = (properties[kCGImagePropertyPixelHeight] as? NSNumber)?.intValue,
              width > 0, height > 0 else { throw ProjectAssetError.unsupportedImage }
        guard width <= maximumPixels / height else { throw ProjectAssetError.imageTooLarge }
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: max(width, height),
            kCGImageSourceShouldCacheImmediately: true
        ] as CFDictionary) else { throw ProjectAssetError.unsupportedImage }
        try Task.checkCancellation()
        return .init(image: image, data: data, typeIdentifier: type as String)
    }
}
