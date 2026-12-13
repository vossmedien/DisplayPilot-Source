import SwiftUI

struct ClipboardShelfSkeleton: View {
    let style: ClipboardOverlayStyle

    var body: some View {
        GeometryReader { geometry in
            let cardWidth = ClipboardShelfMetrics.cardWidth(
                for: style,
                itemCount: 10,
                viewportWidth: geometry.size.width
            )
            ScrollView(.horizontal) {
                HStack(spacing: ClipboardShelfMetrics.itemSpacing) {
                    ForEach(0..<10, id: \.self) { _ in
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(.white.opacity(0.055))
                            .frame(width: cardWidth)
                    }
                }
                .padding(ClipboardShelfMetrics.contentPadding)
            }
            .scrollIndicators(.hidden)
        }
    }
}
