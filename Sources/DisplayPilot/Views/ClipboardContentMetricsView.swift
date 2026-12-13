import Foundation
import SwiftUI

struct ClipboardContentMetricsView: View {
    let kind: ClipboardItemKind
    let metrics: ClipboardContentMetrics

    var body: some View {
        if !labels.isEmpty {
            HStack(spacing: 7) {
                ForEach(Array(labels.enumerated()), id: \.offset) { index, value in
                    Label(value.title, systemImage: value.systemImage)
                        .lineLimit(1)
                        .minimumScaleFactor(0.82)
                        .layoutPriority(index == 0 ? 2 : 1)
                }
            }
            .accessibilityElement(children: .combine)
        }
    }

    private var labels: [(title: String, systemImage: String)] {
        switch kind {
        case .text, .richText, .mixed:
            var values: [(String, String)] = []
            if let characterCount = metrics.characterCount {
                values.append((characterTitle(characterCount), "textformat.abc"))
            }
            if let lineCount = metrics.lineCount, lineCount > 1 {
                values.append((lineTitle(lineCount), "text.alignleft"))
            }
            return values
        case .image:
            var values: [(String, String)] = []
            if let width = metrics.imagePixelWidth, let height = metrics.imagePixelHeight {
                values.append(("\(width) × \(height) px", "aspectratio"))
            }
            if metrics.encodedByteCount > 0 {
                values.append((byteTitle(metrics.encodedByteCount), "externaldrive"))
            }
            return values
        case .files:
            var values: [(String, String)] = []
            if let fileCount = metrics.fileCount {
                values.append((fileTitle(fileCount), "doc.on.doc"))
            }
            if let bytes = metrics.totalFileBytes {
                values.append((byteTitle(bytes), "externaldrive"))
            }
            return values
        case .link:
            return metrics.linkHost.map { [($0, "globe")] } ?? []
        case .color:
            return metrics.colorValue.map { [($0, "eyedropper.halffull")] } ?? []
        case .pdf, .unknown:
            return metrics.encodedByteCount > 0
                ? [(byteTitle(metrics.encodedByteCount), "externaldrive")]
                : []
        }
    }

    private func characterTitle(_ count: Int) -> String {
        count == 1
            ? L10n.string("clipboard.metrics.character.one", "1 Zeichen")
            : L10n.format("clipboard.metrics.character.other", "%@ Zeichen", count.formatted())
    }

    private func lineTitle(_ count: Int) -> String {
        count == 1
            ? L10n.string("clipboard.metrics.line.one", "1 Zeile")
            : L10n.format("clipboard.metrics.line.other", "%@ Zeilen", count.formatted())
    }

    private func fileTitle(_ count: Int) -> String {
        count == 1
            ? L10n.string("clipboard.metrics.file.one", "1 Datei")
            : L10n.format("clipboard.metrics.file.other", "%@ Dateien", count.formatted())
    }

    private func byteTitle(_ count: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: count, countStyle: .file)
    }
}
