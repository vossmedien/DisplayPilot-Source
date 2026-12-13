import SwiftUI

struct ClipboardShelfColorInspector: View {
    let payload: ClipboardColorPayload
    @ObservedObject var store: ClipboardShelfStore

    var body: some View {
        HStack(spacing: 0) {
            ZStack {
                if payload.alpha < 0.9995 { ClipboardTransparencyCheckerboard() }
                Color(
                    .sRGB,
                    red: payload.red,
                    green: payload.green,
                    blue: payload.blue,
                    opacity: payload.alpha
                )
            }
            .frame(minWidth: 220, maxWidth: .infinity, maxHeight: .infinity)
            .accessibilityLabel(L10n.format(
                "clipboard.shelf.preview.color",
                "Farbe %@",
                payload.originalFormattedValue
            ))

            Divider()

            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    Text(L10n.string("clipboard.shelf.inspector.colorFormats", "Farbformate"))
                        .font(.headline)
                    ForEach(colorFormats, id: \.format.id) { row in
                        HStack(spacing: 8) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(row.format.displayTitle)
                                    .font(.caption2.weight(.bold))
                                    .foregroundStyle(.secondary)
                                Text(row.value)
                                    .font(.system(.caption, design: .monospaced))
                                    .textSelection(.enabled)
                            }
                            Spacer(minLength: 4)
                            Button {
                                store.copyGeneratedText(
                                    row.value,
                                    title: L10n.string("clipboard.shelf.inspector.colorValue", "Farbwert")
                                )
                            } label: {
                                Image(systemName: "doc.on.doc")
                            }
                            .buttonStyle(.plain)
                            .help(L10n.string("clipboard.library.item.copy", "Kopieren"))
                        }
                        .padding(8)
                        .background(.quaternary.opacity(0.55), in: RoundedRectangle(cornerRadius: 7))
                    }
                }
                .padding(14)
            }
            .frame(width: 330)
        }
    }

    private var colorFormats: [(format: ColorTextFormat, value: String)] {
        let converter = ColorConversionService()
        let value = ColorValue(
            red: payload.red,
            green: payload.green,
            blue: payload.blue,
            alpha: payload.alpha,
            sourceColorSpace: payload.sourceColorSpaceName
        )
        let options = ColorFormattingOptions(includesAlphaWhenOpaque: false)
        return ColorTextFormat.allCases.map { format in
            (format, converter.format(value, as: format, options: options))
        }
    }
}
