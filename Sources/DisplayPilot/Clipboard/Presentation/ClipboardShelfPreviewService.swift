import CoreGraphics
import Foundation
import ImageIO
@preconcurrency import QuickLookThumbnailing

actor ClipboardShelfPreviewService {
    private struct InFlightPreview {
        let token: UUID
        let task: Task<CGImage?, Never>
    }

    private let maximumCachedImages: Int
    private var cache: [String: CGImage] = [:]
    private var cacheOrder: [String] = []
    private var inFlight: [String: InFlightPreview] = [:]
    private let sourceResolver = ClipboardVisualPreviewSourceResolver()
    private let loadWebPreview: @Sendable (URL, Int) async -> CGImage?

    init(
        maximumCachedImages: Int = 48,
        loadWebPreview: @escaping @Sendable (URL, Int) async -> CGImage? = {
            await ClipboardWebPreviewLoader.load(url: $0, maximumPixelSize: $1)
        }
    ) {
        self.maximumCachedImages = max(maximumCachedImages, 4)
        self.loadWebPreview = loadWebPreview
    }

    func preview(
        for item: ClipboardItem,
        maximumPixelSize: Int = 420,
        allowsWebContent: Bool = false
    ) async -> CGImage? {
        guard !Task.isCancelled else { return nil }
        if let cached = cache[item.id] { return cached }
        let operation: InFlightPreview
        if let existing = inFlight[item.id] {
            operation = existing
        } else {
            guard let source = sourceResolver.source(for: item) else { return nil }
            if case .webpage = source, !allowsWebContent { return nil }
            let token = UUID()
            let pixelSize = max(maximumPixelSize, 64)
            let task = Task.detached(priority: .userInitiated) { [loadWebPreview] in
                switch source {
                case .embeddedImage(let data):
                    Self.decodeThumbnail(data: data, maximumPixelSize: pixelSize)
                case .localFile(let url):
                    await Self.fileThumbnail(url: url, maximumPixelSize: pixelSize)
                case .webpage(let url):
                    await loadWebPreview(url, pixelSize)
                }
            }
            operation = InFlightPreview(token: token, task: task)
            inFlight[item.id] = operation
        }
        let image = await withTaskCancellationHandler {
            await operation.task.value
        } onCancel: {
            operation.task.cancel()
        }
        if inFlight[item.id]?.token == operation.token {
            inFlight[item.id] = nil
        }
        guard !Task.isCancelled, let image else { return nil }
        cache[item.id] = image
        cacheOrder.append(item.id)
        trimCache()
        return image
    }

    func cancelPreview(for itemID: String) {
        inFlight.removeValue(forKey: itemID)?.task.cancel()
    }

    func clear() {
        inFlight.values.forEach { $0.task.cancel() }
        inFlight.removeAll(keepingCapacity: false)
        cache.removeAll(keepingCapacity: false)
        cacheOrder.removeAll(keepingCapacity: false)
    }

    nonisolated private static func decodeThumbnail(
        data: Data,
        maximumPixelSize: Int
    ) -> CGImage? {
        guard !Task.isCancelled,
              let source = CGImageSourceCreateWithData(data as CFData, nil)
        else { return nil }
        let options: CFDictionary = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maximumPixelSize,
            kCGImageSourceShouldCacheImmediately: true
        ] as CFDictionary
        let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options)
        return Task.isCancelled ? nil : image
    }

    nonisolated private static func fileThumbnail(
        url: URL,
        maximumPixelSize: Int
    ) async -> CGImage? {
        guard FileManager.default.fileExists(atPath: url.path), !Task.isCancelled else { return nil }
        let request = QLThumbnailGenerator.Request(
            fileAt: url,
            size: CGSize(width: maximumPixelSize, height: maximumPixelSize),
            scale: 1,
            representationTypes: .thumbnail
        )
        let requestBox = ClipboardQuickLookRequestBox(request)
        return await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                QLThumbnailGenerator.shared.generateBestRepresentation(for: requestBox.request) { representation, _ in
                    continuation.resume(returning: representation?.cgImage)
                }
            }
        } onCancel: {
            QLThumbnailGenerator.shared.cancel(requestBox.request)
        }
    }

    private func trimCache() {
        while cacheOrder.count > maximumCachedImages {
            cache.removeValue(forKey: cacheOrder.removeFirst())
        }
    }
}

private final class ClipboardQuickLookRequestBox: @unchecked Sendable {
    let request: QLThumbnailGenerator.Request

    init(_ request: QLThumbnailGenerator.Request) {
        self.request = request
    }
}
