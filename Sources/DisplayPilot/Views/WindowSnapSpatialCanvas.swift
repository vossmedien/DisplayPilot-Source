import SwiftUI

struct WindowSnapSpatialCanvas: View {
    let isDisabled: Bool
    let onApply: (WindowSnapAction) -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hoveredZone: WindowSnapSpatialZone?

    private let columns = Array(
        repeating: GridItem(.flexible(minimum: 88), spacing: 5),
        count: 3
    )

    var body: some View {
        LazyVGrid(columns: columns, spacing: 5) {
            ForEach(WindowSnapSpatialZone.allCases) { zone in
                Button {
                    onApply(zone.action)
                } label: {
                    VStack(spacing: 5) {
                        Image(systemName: zone.systemImage)
                            .font(.system(size: 18, weight: .medium))
                            .symbolRenderingMode(.hierarchical)

                        Text(zone.title)
                            .font(.caption.weight(.medium))
                            .lineLimit(1)
                            .minimumScaleFactor(0.82)
                    }
                    .frame(maxWidth: .infinity, minHeight: 52)
                    .contentShape(Rectangle())
                }
                .buttonStyle(WindowSnapZoneButtonStyle(isHovered: hoveredZone == zone))
                .disabled(isDisabled)
                .onHover { isHovered in
                    withAnimation(reduceMotion ? nil : .easeOut(duration: 0.1)) {
                        hoveredZone = isHovered ? zone : (hoveredZone == zone ? nil : hoveredZone)
                    }
                }
                .help(zone.title)
                .accessibilityLabel(zone.title)
                .accessibilityHint(L10n.string(
                    "windows.snap.spatial.hint",
                    "Positioniert das fokussierte Fenster im gewählten Bereich."
                ))
            }
        }
        .padding(5)
        .background(.primary.opacity(0.035), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .stroke(.primary.opacity(0.09), lineWidth: 1)
        }
    }
}

private struct WindowSnapZoneButtonStyle: ButtonStyle {
    let isHovered: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(isHovered ? Color.accentColor : Color.primary)
            .background(
                isHovered || configuration.isPressed
                    ? Color.accentColor.opacity(configuration.isPressed ? 0.22 : 0.14)
                    : Color.primary.opacity(0.035),
                in: RoundedRectangle(cornerRadius: 6, style: .continuous)
            )
            .overlay {
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .stroke(
                        isHovered ? Color.accentColor.opacity(0.85) : Color.primary.opacity(0.08),
                        lineWidth: isHovered ? 1.5 : 1
                    )
            }
            .opacity(configuration.isPressed ? 0.82 : 1)
    }
}
