import SwiftUI

struct QuickActionIconButton: View {
    let title: String
    let systemImage: String
    let isActive: Bool
    var activeColor: Color = .accentColor
    let isDisabled: Bool
    let action: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            VStack(spacing: 3) {
                Image(systemName: systemImage)
                    .font(.system(size: 15, weight: .semibold))
                Text(title)
                    .font(.caption2.weight(.medium))
                    .lineLimit(1)
                    .minimumScaleFactor(0.68)
            }
            .frame(maxWidth: .infinity)
            .frame(height: 42)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .frame(maxWidth: .infinity)
        .frame(height: 42)
        .disabled(isDisabled)
        .foregroundStyle(buttonForeground)
        .background(buttonFill, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .stroke(buttonStroke, lineWidth: isActive ? 1.3 : 1)
        }
        .onHover { isHovered = $0 }
        .displayPilotAnimation(.snappy(duration: 0.14), value: isHovered)
        .displayPilotAnimation(.snappy(duration: 0.14), value: isActive)
        .accessibilityLabel(title)
    }

    private var buttonForeground: Color {
        if isActive {
            return activeColor
        }

        return isDisabled ? .secondary.opacity(0.75) : .primary
    }

    private var buttonFill: some ShapeStyle {
        if isActive {
            return AnyShapeStyle(activeColor.opacity(0.16))
        }

        if isHovered && !isDisabled {
            return AnyShapeStyle(.primary.opacity(0.08))
        }

        return AnyShapeStyle(.thinMaterial)
    }

    private var buttonStroke: Color {
        if isActive {
            return activeColor.opacity(0.85)
        }

        if isHovered && !isDisabled {
            return .primary.opacity(0.28)
        }

        return .primary.opacity(0.12)
    }
}
