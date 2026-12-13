import Foundation
import ImageIO

struct ClipboardImageMetadata: Codable, Equatable, Sendable {
    static let currentVersion = 1
    static let representationTypeIdentifier = "de.vossmedien.DisplayPilot.clipboard-image-metadata.v1"

    var version: Int
    var pixelWidth: Int
    var pixelHeight: Int

    init(version: Int = Self.currentVersion, pixelWidth: Int, pixelHeight: Int) {
        self.version = max(version, 1)
        self.pixelWidth = max(pixelWidth, 0)
        self.pixelHeight = max(pixelHeight, 0)
    }

    func encodedRepresentation(representationIndex: Int) throws -> ClipboardRepresentation {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return ClipboardRepresentation(
            representationIndex: representationIndex,
            typeIdentifier: Self.representationTypeIdentifier,
            kind: .custom,
            data: try encoder.encode(self)
        )
    }

    static func decode(from representation: ClipboardRepresentation) -> ClipboardImageMetadata? {
        guard representation.typeIdentifier == representationTypeIdentifier else { return nil }
        return try? JSONDecoder().decode(ClipboardImageMetadata.self, from: representation.data)
    }
}

struct ClipboardContentMetrics: Equatable, Sendable {
    var characterCount: Int?
    var lineCount: Int?
    var encodedByteCount: Int64
    var imagePixelWidth: Int?
    var imagePixelHeight: Int?
    var fileCount: Int?
    var totalFileBytes: Int64?
    var linkHost: String?
    var colorValue: String?

    static let empty = ClipboardContentMetrics(encodedByteCount: 0)
}

struct ClipboardContentMetricsResolver: Sendable {
    typealias FileSizeProvider = @Sendable (URL) -> Int64?

    private let fileSizeProvider: FileSizeProvider

    init(fileSizeProvider: @escaping FileSizeProvider = Self.localFileSize) {
        self.fileSizeProvider = fileSizeProvider
    }

    func resolve(
        for item: ClipboardItem,
        fullText: String?,
        colorResolution: ClipboardColorResolution? = nil
    ) -> ClipboardContentMetrics {
        let contentByteCount: Int
        if item.kind == .image {
            contentByteCount = item.representations
                .filter { $0.kind == .image }
                .reduce(0) { $0 + $1.byteCount }
        } else {
            contentByteCount = item.representations.reduce(0) { $0 + $1.byteCount }
        }
        var metrics = ClipboardContentMetrics(
            encodedByteCount: Int64(contentByteCount)
        )

        if shouldMeasureText(for: item.kind), let fullText {
            metrics.characterCount = fullText.count
            metrics.lineCount = fullText.isEmpty ? 0 : fullText.reduce(into: 1) { count, character in
                if character.isNewline { count += 1 }
            }
        }

        if item.kind == .image || item.representations.contains(where: { $0.kind == .image }),
           let dimensions = storedImageDimensions(in: item.representations)
                ?? imageDimensions(in: item.representations) {
            metrics.imagePixelWidth = dimensions.width
            metrics.imagePixelHeight = dimensions.height
        }

        let fileURLs = uniqueFileURLs(in: item.representations)
        if item.kind == .files || !fileURLs.isEmpty {
            metrics.fileCount = fileURLs.count
            let sizes = fileURLs.compactMap(fileSizeProvider)
            if !fileURLs.isEmpty, sizes.count == fileURLs.count {
                metrics.totalFileBytes = sizes.reduce(0, +)
            }
        }

        if item.kind == .link, let fullText, let url = URL(string: fullText.trimmingCharacters(in: .whitespacesAndNewlines)) {
            metrics.linkHost = url.host?.replacingOccurrences(of: "www.", with: "")
        }

        if item.kind == .color {
            metrics.colorValue = colorResolution?.originalValue ?? fullText
        }
        return metrics
    }

    func resolve(forSnippetText text: String) -> ClipboardContentMetrics {
        ClipboardContentMetrics(
            characterCount: text.count,
            lineCount: text.isEmpty ? 0 : text.reduce(into: 1) { count, character in
                if character.isNewline { count += 1 }
            },
            encodedByteCount: Int64(text.utf8.count)
        )
    }

    private func shouldMeasureText(for kind: ClipboardItemKind) -> Bool {
        switch kind {
        case .text, .richText, .link, .color, .mixed: true
        case .image, .files, .pdf, .unknown: false
        }
    }

    private func imageDimensions(in representations: [ClipboardRepresentation]) -> (width: Int, height: Int)? {
        for representation in representations where representation.kind == .image {
            guard let source = CGImageSourceCreateWithData(representation.data as CFData, nil),
                  let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
                  let width = integer(from: properties[kCGImagePropertyPixelWidth]),
                  let height = integer(from: properties[kCGImagePropertyPixelHeight]),
                  width > 0,
                  height > 0 else { continue }
            return (width, height)
        }
        return nil
    }

    private func storedImageDimensions(
        in representations: [ClipboardRepresentation]
    ) -> (width: Int, height: Int)? {
        guard let metadata = representations.lazy.compactMap(ClipboardImageMetadata.decode).first,
              metadata.pixelWidth > 0,
              metadata.pixelHeight > 0 else { return nil }
        return (metadata.pixelWidth, metadata.pixelHeight)
    }

    private func integer(from value: Any?) -> Int? {
        if let number = value as? NSNumber { return number.intValue }
        if let value = value as? Int { return value }
        return nil
    }

    private func uniqueFileURLs(in representations: [ClipboardRepresentation]) -> [URL] {
        var seen = Set<String>()
        var urls: [URL] = []
        for representation in representations where representation.kind == .fileURLs {
            guard let value = representation.stringValue else { continue }
            for line in value.split(whereSeparator: \.isNewline).map(String.init) {
                let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !trimmed.isEmpty else { continue }
                let url = URL(string: trimmed).flatMap { $0.isFileURL ? $0 : nil }
                    ?? URL(fileURLWithPath: trimmed)
                let key = url.standardizedFileURL.path
                guard seen.insert(key).inserted else { continue }
                urls.append(url)
            }
        }
        return urls
    }

    private static func localFileSize(_ url: URL) -> Int64? {
        guard url.isFileURL,
              let values = try? url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey]),
              values.isRegularFile == true,
              let size = values.fileSize else { return nil }
        return Int64(size)
    }
}
