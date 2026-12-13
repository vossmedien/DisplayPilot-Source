import CoreGraphics
import Foundation
import ImageIO

actor VisionClipboardOCRService: ClipboardOCRRecognizing {
    private static let maximumInputBytes = 50 * 1_024 * 1_024
    private static let maximumOutputCharacters = 200_000
    private let recognizer = VisionScreenRecognitionService()

    func recognizeText(in item: ClipboardItem) async throws -> String? {
        let representations = item.representations
            .filter { $0.kind == .image }
            .prefix(3)
        var consumedBytes = 0
        var lines: [String] = []
        for representation in representations {
            try Task.checkCancellation()
            guard representation.data.count <= Self.maximumInputBytes - consumedBytes else { break }
            consumedBytes += representation.data.count
            guard let image = image(from: representation.data) else { continue }
            do {
                let result = try await recognizer.recognizeText(
                    in: image,
                    configuration: ScreenTextRecognitionConfiguration(
                        automaticallyDetectsLanguage: true,
                        preservesLineBreaks: true,
                        usesLanguageCorrection: true,
                        prefersAccuracy: true,
                        outputFormat: .plainText
                    )
                )
                lines.append(contentsOf: result.text.split(whereSeparator: \.isNewline).map(String.init))
            } catch ScreenTextRecognitionError.noTextFound {
                continue
            }
            if lines.joined(separator: "\n").count >= Self.maximumOutputCharacters { break }
        }
        let uniqueLines = lines.reduce(into: [String]()) { result, line in
            let normalized = line.trimmingCharacters(in: .whitespacesAndNewlines)
            if !normalized.isEmpty, result.last != normalized { result.append(normalized) }
        }
        guard !uniqueLines.isEmpty else { return nil }
        return String(uniqueLines.joined(separator: "\n").prefix(Self.maximumOutputCharacters))
    }

    private func image(from data: Data) -> CGImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        return CGImageSourceCreateImageAtIndex(source, 0, [
            kCGImageSourceShouldCache: false,
            kCGImageSourceShouldAllowFloat: true
        ] as CFDictionary)
    }
}
