import SwiftUI

struct ScalingFixedSliderTrack: View {
    var body: some View {
        Capsule()
            .fill(.quaternary)
            .frame(height: 4)
            .overlay {
                Circle()
                    .fill(.secondary)
                    .frame(width: 10, height: 10)
            }
            .frame(height: 16)
            .accessibilityHidden(true)
    }
}

struct ScalingSliderLabels: View {
    var body: some View {
        HStack {
            Label(L10n.string("scaling.largerText", "Größer"), systemImage: "textformat.size.smaller")
                .labelStyle(.titleAndIcon)

            Spacer()

            Label(L10n.string("scaling.moreSpace", "Mehr Platz"), systemImage: "arrow.up.left.and.arrow.down.right")
                .labelStyle(.titleAndIcon)
        }
        .font(.caption2)
        .foregroundStyle(.secondary)
    }
}
