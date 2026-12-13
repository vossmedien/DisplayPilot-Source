import Foundation
import UniformTypeIdentifiers

enum ClipboardShelfVisualPreviewKind: Equatable, Sendable {
    case image
    case video
    case webpage
    case file
}

enum ClipboardVisualPreviewSource: Sendable {
    case embeddedImage(Data)
    case localFile(URL)
    case webpage(URL)
}

struct ClipboardVisualPreviewSourceResolver: Sendable {
    func source(for item: ClipboardItem) -> ClipboardVisualPreviewSource? {
        if let data = item.representations.first(where: { $0.kind == .image })?.data {
            return .embeddedImage(data)
        }
        if let fileURL = firstFileURL(in: item) {
            return .localFile(fileURL)
        }
        if item.kind == .link, let url = webpageURL(in: item) {
            return .webpage(url)
        }
        return nil
    }

    func kind(for item: ClipboardItem) -> ClipboardShelfVisualPreviewKind? {
        if item.representations.contains(where: { $0.kind == .image }) { return .image }
        if let fileURL = firstFileURL(in: item) {
            guard let type = UTType(filenameExtension: fileURL.pathExtension) else { return .file }
            if type.conforms(to: .movie) { return .video }
            if type.conforms(to: .image) { return .image }
            return .file
        }
        return item.kind == .link && webpageURL(in: item) != nil ? .webpage : nil
    }

    func videoURL(for item: ClipboardItem) -> URL? {
        guard let url = firstFileURL(in: item),
              UTType(filenameExtension: url.pathExtension)?.conforms(to: .movie) == true
        else { return nil }
        return url
    }

    func firstFileURL(in item: ClipboardItem) -> URL? {
        for representation in item.representations where representation.kind == .fileURLs {
            guard let value = representation.stringValue else { continue }
            for rawLine in value.split(whereSeparator: \.isNewline) {
                let line = String(rawLine).trimmingCharacters(in: .whitespacesAndNewlines)
                guard !line.isEmpty else { continue }
                let url = URL(string: line).flatMap { $0.isFileURL ? $0 : nil }
                    ?? URL(fileURLWithPath: line)
                guard url.isFileURL else { continue }
                return url.standardizedFileURL
            }
        }
        return nil
    }

    private func webpageURL(in item: ClipboardItem) -> URL? {
        for representation in item.representations where representation.kind == .url || representation.kind == .plainText {
            guard let value = representation.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines),
                  let url = URL(string: value),
                  let scheme = url.scheme?.lowercased(),
                  scheme == "https" || scheme == "http"
            else { continue }
            return url
        }
        return nil
    }
}
