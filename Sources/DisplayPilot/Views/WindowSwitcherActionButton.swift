import SwiftUI

struct WindowSwitcherActionButton: View {
    let windowAction: WindowSwitcherAction
    let onHover: (WindowSwitcherActionHint?) -> Void
    let perform: () -> Void

    init(
        windowAction: WindowSwitcherAction,
        onHover: @escaping (WindowSwitcherActionHint?) -> Void = { _ in },
        perform: @escaping () -> Void
    ) {
        self.windowAction = windowAction
        self.onHover = onHover
        self.perform = perform
    }

    var body: some View {
        Button(action: perform) {
            Label(windowAction.title, systemImage: windowAction.systemImage)
                .labelStyle(.iconOnly)
                .frame(width: 28, height: 24)
        }
        .buttonStyle(.borderless)
        .accessibilityLabel(windowAction.title)
        .accessibilityHint(windowAction.helpWithShortcut)
        .onHover { onHover($0 ? windowAction.hint : nil) }
    }
}

struct WindowSwitcherDirectCloseButton: View {
    let itemTitle: String
    let perform: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: perform) {
            Image(systemName: "xmark")
                .font(.system(size: 10, weight: .bold))
                .foregroundStyle(isHovered ? Color.white : Color.primary)
                .frame(width: 22, height: 22)
                .background(
                    isHovered ? AnyShapeStyle(Color.red) : AnyShapeStyle(.regularMaterial),
                    in: Circle()
                )
                .overlay {
                    Circle()
                        .stroke(.primary.opacity(isHovered ? 0 : 0.16), lineWidth: 1)
                }
                .shadow(color: .black.opacity(0.18), radius: 3, x: 0, y: 1)
        }
        .buttonStyle(.plain)
        .help(WindowSwitcherAction.close.helpWithShortcut)
        .accessibilityLabel(
            L10n.format("windowSwitcher.item.close", "„%@“ schließen", itemTitle)
        )
        .accessibilityHint(WindowSwitcherAction.close.helpWithShortcut)
        .onHover { isHovered = $0 }
    }
}

struct WindowSwitcherActionTooltip: View {
    let hint: WindowSwitcherActionHint

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: hint.systemImage)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
                .frame(width: 14)

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(hint.title)
                        .font(.caption.weight(.semibold))

                    if let shortcut = hint.shortcut {
                        Text(shortcut)
                            .font(.caption2.monospaced().weight(.semibold))
                            .foregroundStyle(.secondary)
                    }
                }

                Text(hint.detail)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer(minLength: 0)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.thickMaterial, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .stroke(.primary.opacity(0.14), lineWidth: 1)
        }
        .shadow(color: .black.opacity(0.22), radius: 8, x: 0, y: 4)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
