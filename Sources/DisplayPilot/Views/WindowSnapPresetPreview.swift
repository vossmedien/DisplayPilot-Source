import SwiftUI

struct WindowSnapPresetPreview: View {
    let preset: WindowSnapPreset
    var showsGrid = true

    var body: some View {
        GeometryReader { proxy in
            let frame = preset.previewFrame
            ZStack(alignment: .topLeading) {
                RoundedRectangle(cornerRadius: 5, style: .continuous)
                    .fill(Color.secondary.opacity(0.08))
                    .overlay {
                        RoundedRectangle(cornerRadius: 5, style: .continuous)
                            .stroke(Color.secondary.opacity(0.28), lineWidth: 1)
                    }

                if showsGrid {
                    PresetPreviewGrid()
                        .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                }

                RoundedRectangle(cornerRadius: 3, style: .continuous)
                    .fill(Color.accentColor.opacity(0.78))
                    .overlay {
                        RoundedRectangle(cornerRadius: 3, style: .continuous)
                            .stroke(Color.accentColor.opacity(0.95), lineWidth: 1)
                    }
                    .frame(
                        width: max(5, proxy.size.width * frame.width),
                        height: max(4, proxy.size.height * frame.height)
                    )
                    .position(
                        x: proxy.size.width * (frame.x + frame.width / 2),
                        y: proxy.size.height * (1 - frame.y - frame.height / 2)
                    )
            }
        }
        .aspectRatio(16 / 10, contentMode: .fit)
        .accessibilityLabel(preset.accessibilitySummary)
    }
}

private struct PresetPreviewGrid: View {
    var body: some View {
        GeometryReader { proxy in
            Path { path in
                path.move(to: CGPoint(x: proxy.size.width / 3, y: 0))
                path.addLine(to: CGPoint(x: proxy.size.width / 3, y: proxy.size.height))
                path.move(to: CGPoint(x: proxy.size.width * 2 / 3, y: 0))
                path.addLine(to: CGPoint(x: proxy.size.width * 2 / 3, y: proxy.size.height))
                path.move(to: CGPoint(x: 0, y: proxy.size.height / 3))
                path.addLine(to: CGPoint(x: proxy.size.width, y: proxy.size.height / 3))
                path.move(to: CGPoint(x: 0, y: proxy.size.height * 2 / 3))
                path.addLine(to: CGPoint(x: proxy.size.width, y: proxy.size.height * 2 / 3))
            }
            .stroke(Color.secondary.opacity(0.14), lineWidth: 1)
        }
    }
}
