import AppKit
@preconcurrency import LinkPresentation

@MainActor
enum ClipboardWebPreviewLoader {
    static func load(url: URL, maximumPixelSize: Int) async -> CGImage? {
        guard isAllowed(url) else { return nil }
        let providerBox = ClipboardLinkMetadataProviderBox()
        providerBox.provider.shouldFetchSubresources = true
        let timeoutTask = Task { @MainActor in
            do {
                try await Task.sleep(for: .seconds(2.5))
            } catch {
                return
            }
            guard !Task.isCancelled else { return }
            providerBox.provider.cancel()
        }
        defer { timeoutTask.cancel() }
        let metadata: LPLinkMetadata
        do {
            metadata = try await withTaskCancellationHandler {
                try await providerBox.provider.startFetchingMetadata(for: url)
            } onCancel: {
                providerBox.provider.cancel()
            }
        } catch {
            return nil
        }
        guard !Task.isCancelled,
              let itemProvider = metadata.imageProvider ?? metadata.iconProvider,
              let image = await loadImage(from: itemProvider)
        else { return nil }
        return thumbnail(image, maximumPixelSize: maximumPixelSize)
    }

    private static func loadImage(from provider: NSItemProvider) async -> NSImage? {
        let box = await withCheckedContinuation { continuation in
            provider.loadObject(ofClass: NSImage.self) { object, _ in
                continuation.resume(
                    returning: (object as? NSImage).map(ClipboardLinkImageBox.init)
                )
            }
        }
        return box?.image
    }

    private static func isAllowed(_ url: URL) -> Bool {
        guard url.scheme?.lowercased() == "https",
              let host = url.host?.lowercased(),
              !host.isEmpty,
              host != "localhost",
              !host.hasSuffix(".local"),
              !host.hasSuffix(".internal"),
              !isPrivateIPv4(host)
        else { return false }
        return true
    }

    private static func isPrivateIPv4(_ host: String) -> Bool {
        let octets = host.split(separator: ".").compactMap { UInt8($0) }
        guard octets.count == 4 else { return false }
        return octets[0] == 10
            || octets[0] == 127
            || (octets[0] == 169 && octets[1] == 254)
            || (octets[0] == 172 && (16...31).contains(octets[1]))
            || (octets[0] == 192 && octets[1] == 168)
    }

    private static func thumbnail(_ image: NSImage, maximumPixelSize: Int) -> CGImage? {
        let maximum = CGFloat(max(maximumPixelSize, 64))
        let source = image.size
        guard source.width > 0, source.height > 0 else { return nil }
        let scale = min(maximum / source.width, maximum / source.height, 1)
        let size = NSSize(width: max(source.width * scale, 1), height: max(source.height * scale, 1))
        let rendered = NSImage(size: size)
        rendered.lockFocus()
        NSGraphicsContext.current?.imageInterpolation = .high
        image.draw(
            in: NSRect(origin: .zero, size: size),
            from: NSRect(origin: .zero, size: source),
            operation: .copy,
            fraction: 1
        )
        rendered.unlockFocus()
        var rect = NSRect(origin: .zero, size: size)
        return rendered.cgImage(forProposedRect: &rect, context: nil, hints: nil)
    }
}

private final class ClipboardLinkMetadataProviderBox: @unchecked Sendable {
    let provider = LPMetadataProvider()
}

private final class ClipboardLinkImageBox: @unchecked Sendable {
    let image: NSImage

    init(_ image: NSImage) {
        self.image = image
    }
}
