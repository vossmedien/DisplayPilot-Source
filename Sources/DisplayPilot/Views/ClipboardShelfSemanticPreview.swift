import SwiftUI

struct ClipboardShelfSemanticPreview: View {
    let item: ClipboardShelfPresentationItem
    let style: ClipboardOverlayStyle
    let title: String
    let icon: String

    var body: some View {
        switch item.previewStyle {
        case .color(let hex):
            colorPreview(hex: hex, payload: item.colorPayload)
        case .code(let language):
            codePreview(label: language ?? L10n.string("clipboard.shelf.preview.code", "Code"))
        case .json:
            codePreview(label: "JSON")
        case .link:
            textPreview
        case .file(let name):
            filePreview(name: name)
        case .video(let name):
            videoPreview(name: name)
        case .plain:
            textPreview
        }
    }

    private var textPreview: some View {
        VStack(alignment: .leading, spacing: 7) {
            if item.isSnippet {
                Text(item.title)
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Text(item.previewText.isEmpty ? item.title : item.previewText)
                .font(.system(size: 14))
                .foregroundStyle(.primary.opacity(0.9))
                .lineSpacing(3)
                .lineLimit(style == .preview ? 12 : 9)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .padding(13)
        .help(item.previewText)
    }

    private func colorPreview(hex: String, payload: ClipboardColorPayload?) -> some View {
        ZStack(alignment: .bottomLeading) {
            if payload?.alpha ?? 1 < 0.9995 {
                ClipboardTransparencyCheckerboard()
            }
            clipboardColor(hex, payload: payload)
            HStack(spacing: 7) {
                Image(systemName: "eyedropper.halffull")
                Text(item.previewText.isEmpty ? hex : item.previewText)
                    .monospaced()
                    .fontWeight(.regular)
                    .lineLimit(2)
            }
            .font(.system(size: 13))
            .foregroundStyle(.primary)
            .padding(.horizontal, 9)
            .frame(height: 28)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
            .padding(12)
        }
        .accessibilityLabel(L10n.format("clipboard.shelf.preview.color", "Farbe %@", hex))
    }

    private func codePreview(label: String) -> some View {
        Text(item.previewText)
            .font(.system(size: 13, design: .monospaced))
            .foregroundStyle(.primary.opacity(0.9))
            .lineSpacing(3)
            .lineLimit(style == .preview ? 12 : 9)
            .textSelection(.disabled)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .padding(13)
            .help(label)
    }

    private func filePreview(name: String) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            Label(name, systemImage: "doc.fill")
                .font(.system(size: 13))
                .lineLimit(2)
            previewText(font: .system(size: style == .preview ? 12.5 : 11.5, design: .monospaced))
            Spacer(minLength: 0)
        }
        .padding(14)
    }

    private func videoPreview(name: String) -> some View {
        VStack(spacing: 10) {
            Image(systemName: "play.rectangle.fill")
                .font(.system(size: 28))
                .foregroundStyle(.secondary)
            Text(name)
                .font(.system(size: 13))
                .lineLimit(2)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(14)
    }

    private func previewText(font: Font) -> some View {
        Text(item.previewText)
            .font(font)
            .foregroundStyle(.secondary)
            .lineLimit(style == .preview ? 8 : 5)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func clipboardColor(_ hex: String, payload: ClipboardColorPayload?) -> Color {
        if let payload {
            return Color(
                .sRGB,
                red: payload.red,
                green: payload.green,
                blue: payload.blue,
                opacity: payload.alpha
            )
        }
        let digits = hex.trimmingCharacters(in: CharacterSet(charactersIn: "#"))
        guard let value = UInt64(digits, radix: 16) else { return .clear }
        let includesAlpha = digits.count == 8
        let shift = includesAlpha ? 8 : 0
        return Color(
            red: Double((value >> (16 + shift)) & 0xFF) / 255,
            green: Double((value >> (8 + shift)) & 0xFF) / 255,
            blue: Double((value >> shift) & 0xFF) / 255,
            opacity: includesAlpha ? Double(value & 0xFF) / 255 : 1
        )
    }
}

struct ClipboardTransparencyCheckerboard: View {
    var body: some View {
        let tileSize: CGFloat = 10
        Canvas { @Sendable context, size in
            let columns = Int(ceil(size.width / tileSize))
            let rows = Int(ceil(size.height / tileSize))
            for row in 0..<rows {
                for column in 0..<columns {
                    let value = (row + column).isMultiple(of: 2) ? 0.82 : 0.62
                    let rect = CGRect(
                        x: CGFloat(column) * tileSize,
                        y: CGFloat(row) * tileSize,
                        width: tileSize,
                        height: tileSize
                    )
                    context.fill(Path(rect), with: .color(.white.opacity(value)))
                }
            }
        }
        .accessibilityHidden(true)
    }
}
