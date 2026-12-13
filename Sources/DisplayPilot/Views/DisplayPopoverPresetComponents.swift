import SwiftUI

struct PresetTile: View {
    let preset: DisplayPreset
    let title: String
    let subtitle: String
    let isActive: Bool
    let isDisabled: Bool
    let action: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 9) {
                Image(systemName: preset.symbolName)
                    .font(.system(size: 17, weight: .semibold))
                    .frame(width: 22)

                VStack(alignment: .leading, spacing: 1) {
                    Text(title)
                        .font(.caption.weight(.semibold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)

                    Text(subtitle)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                Spacer()

                if isActive {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(.green)
                        .font(.system(size: 13, weight: .semibold))
                }
            }
            .padding(.horizontal, 9)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(isDisabled)
        .frame(maxWidth: .infinity)
        .frame(height: 48)
        .background(tileFill, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .stroke(tileStroke, lineWidth: isActive ? 1.4 : 1)
        }
        .scaleEffect(isHovered && !isDisabled ? 1.015 : 1)
        .displayPilotAnimation(.snappy(duration: 0.14), value: isHovered)
        .displayPilotAnimation(.snappy(duration: 0.14), value: isActive)
        .onHover { isHovered = $0 }
        .help(title)
        .accessibilityIdentifier("layout-\(preset.id)")
        .accessibilityLabel(title)
        .accessibilityHint(subtitle)
    }

    private var tileFill: some ShapeStyle {
        if isActive {
            return AnyShapeStyle(.tint.opacity(0.16))
        }

        if isHovered && !isDisabled {
            return AnyShapeStyle(.primary.opacity(0.08))
        }

        return AnyShapeStyle(.thinMaterial)
    }

    private var tileStroke: Color {
        if isActive {
            return .accentColor
        }

        if isHovered && !isDisabled {
            return .primary.opacity(0.28)
        }

        return .primary.opacity(0.12)
    }
}

struct WorkspaceProfileTile: View {
    let profile: WorkspaceProfile
    let isActive: Bool
    let subtitle: String
    @State private var isHovered = false

    var body: some View {
        HStack(spacing: 9) {
            Image(systemName: profile.systemImage)
                .font(.system(size: 16, weight: .semibold))
                .frame(width: 21)

            VStack(alignment: .leading, spacing: 1) {
                Text(profile.name)
                    .font(.caption.weight(.semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)

                Text(subtitle)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.72)
            }

            Spacer(minLength: 4)

            if isActive {
                Image(systemName: "checkmark.circle.fill")
                    .foregroundStyle(.green)
                    .font(.system(size: 13, weight: .semibold))
            }
        }
        .padding(.horizontal, 9)
        .contentShape(Rectangle())
        .frame(maxWidth: .infinity)
        .frame(height: 48)
        .background(tileFill, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .stroke(tileStroke, lineWidth: isActive ? 1.4 : 1)
        }
        .scaleEffect(isHovered ? 1.015 : 1)
        .displayPilotAnimation(.snappy(duration: 0.14), value: isHovered)
        .displayPilotAnimation(.snappy(duration: 0.14), value: isActive)
        .onHover { isHovered = $0 }
        .help(subtitle)
        .accessibilityLabel(profile.name)
        .accessibilityHint(subtitle)
    }

    private var tileFill: some ShapeStyle {
        if isActive {
            return AnyShapeStyle(.tint.opacity(0.16))
        }

        if isHovered {
            return AnyShapeStyle(.primary.opacity(0.08))
        }

        return AnyShapeStyle(.thinMaterial)
    }

    private var tileStroke: Color {
        if isActive {
            return .accentColor
        }

        if isHovered {
            return .primary.opacity(0.26)
        }

        return .primary.opacity(0.12)
    }
}
