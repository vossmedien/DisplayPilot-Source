import SwiftUI

struct WorkspaceBuilderPhaseSection<Content: View>: View {
    let phase: WorkspaceBuilderPhase
    @ViewBuilder var content: Content

    init(phase: WorkspaceBuilderPhase, @ViewBuilder content: () -> Content) {
        self.phase = phase
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header
            content
        }
        .padding(14)
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private var header: some View {
        HStack(alignment: .top, spacing: 10) {
            ZStack {
                Circle()
                    .fill(Color.accentColor)
                Text("\(phase.number)")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.white)
            }
            .frame(width: 24, height: 24)

            Image(systemName: phase.systemImage)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(Color.accentColor)
                .frame(width: 18)

            VStack(alignment: .leading, spacing: 3) {
                Text(phase.title)
                    .font(.subheadline.weight(.semibold))
                Text(phase.detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}
