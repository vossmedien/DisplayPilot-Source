import SwiftUI

struct InputDeviceRow: View {
    let device: DisplayInputDevice
    let displayName: String
    let isWorking: Bool
    let workingSourceID: String?
    let currentSourceID: String?
    let onSelect: (DisplayInputSource) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 8) {
                Image(systemName: device.display == .lg ? "tv" : "display")
                    .font(.system(size: 14, weight: .semibold))
                    .frame(width: 18)

                Text(displayName)
                    .font(.caption.weight(.semibold))
                    .lineLimit(1)

                Spacer()

                Text(device.backend.title)
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(.thinMaterial, in: Capsule())
            }

            HStack(spacing: 6) {
                ForEach(device.sources) { source in
                    InputSourceButton(
                        source: source,
                        isWorking: isWorking,
                        isActive: currentSourceID == source.id || workingSourceID == source.id
                    ) {
                        onSelect(source)
                    }
                }
            }
        }
        .padding(8)
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .stroke(.primary.opacity(0.10), lineWidth: 1)
        }
    }
}

struct InputSourceButton: View {
    let source: DisplayInputSource
    let isWorking: Bool
    let isActive: Bool
    let action: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: source.systemImage)
                    .font(.system(size: 12, weight: .semibold))

                Text(source.title)
                    .font(.caption.weight(.semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 6)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(isWorking)
        .background(buttonFill, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .stroke(buttonStroke, lineWidth: 1)
        }
        .onHover { isHovered = $0 }
        .displayPilotAnimation(.snappy(duration: 0.14), value: isHovered)
        .help(source.title)
        .accessibilityIdentifier("input-\(source.id)")
        .accessibilityLabel(source.title)
    }

    private var buttonFill: some ShapeStyle {
        if isActive {
            return AnyShapeStyle(.tint.opacity(0.18))
        }

        if isHovered && !isWorking {
            return AnyShapeStyle(.primary.opacity(0.09))
        }

        return AnyShapeStyle(.regularMaterial)
    }

    private var buttonStroke: Color {
        if isActive {
            return .accentColor
        }

        if isHovered && !isWorking {
            return .primary.opacity(0.26)
        }

        return .primary.opacity(0.12)
    }
}
