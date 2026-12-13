import SwiftUI

struct WindowSwitcherIconItem: View {
    let item: WindowSwitcherPresentationItem
    let isSelected: Bool

    var body: some View {
        VStack(spacing: 8) {
            AppIconView(bundleIdentifier: item.bundleIdentifier, size: 44)
            WindowSwitcherItemTitle(item: item, alignment: .center)
        }
        .padding(10)
        .frame(minHeight: 112)
        .background(itemBackground, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(borderStyle, lineWidth: isSelected ? 2 : 1)
        }
        .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .help(itemHelp)
        .accessibilityLabel(itemAccessibilityLabel)
        .accessibilityHint(L10n.string("windowSwitcher.item.focus.help", "Auswählen, um dieses Fenster zu aktivieren."))
    }

    private var itemBackground: AnyShapeStyle {
        isSelected ? AnyShapeStyle(.selection.opacity(0.32)) : AnyShapeStyle(Color.primary.opacity(0.065))
    }

    private var borderStyle: AnyShapeStyle {
        isSelected ? AnyShapeStyle(Color.accentColor) : AnyShapeStyle(Color.primary.opacity(0.10))
    }

    private var itemHelp: String {
        L10n.format("windowSwitcher.item.help", "%@ von %@ fokussieren", item.displayTitle, item.appName)
    }

    private var itemAccessibilityLabel: String {
        "\(item.appName), \(item.displayTitle)"
    }
}

struct WindowSwitcherTitleRow: View {
    let item: WindowSwitcherPresentationItem
    let isSelected: Bool

    var body: some View {
        HStack(spacing: 10) {
            AppIconView(bundleIdentifier: item.bundleIdentifier, size: 28)
            WindowSwitcherItemTitle(item: item)
            Spacer()
            WindowSwitcherBadges(item: item)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(itemBackground, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .stroke(borderStyle, lineWidth: isSelected ? 2 : 1)
        }
        .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .help(itemHelp)
        .accessibilityLabel(itemAccessibilityLabel)
        .accessibilityHint(L10n.string("windowSwitcher.item.focus.help", "Auswählen, um dieses Fenster zu aktivieren."))
    }

    private var itemBackground: AnyShapeStyle {
        isSelected ? AnyShapeStyle(.selection.opacity(0.34)) : AnyShapeStyle(Color.primary.opacity(0.065))
    }

    private var borderStyle: AnyShapeStyle {
        isSelected ? AnyShapeStyle(Color.accentColor) : AnyShapeStyle(Color.primary.opacity(0.08))
    }

    private var itemHelp: String {
        L10n.format("windowSwitcher.item.help", "%@ von %@ fokussieren", item.displayTitle, item.appName)
    }

    private var itemAccessibilityLabel: String {
        "\(item.appName), \(item.displayTitle)"
    }
}

struct WindowSwitcherCompactRow: View {
    let item: WindowSwitcherPresentationItem
    let isSelected: Bool

    var body: some View {
        HStack(spacing: 8) {
            AppIconView(bundleIdentifier: item.bundleIdentifier, size: 22)

            VStack(alignment: .leading, spacing: 1) {
                Text(item.displayTitle)
                    .font(.caption.weight(.semibold))
                    .lineLimit(1)
                Text(item.appName)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            Spacer(minLength: 8)

            WindowSwitcherBadges(item: item)
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 6)
        .background(itemBackground, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .stroke(borderStyle, lineWidth: isSelected ? 1.5 : 1)
        }
        .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        .help(L10n.format("windowSwitcher.item.help", "%@ von %@ fokussieren", item.displayTitle, item.appName))
        .accessibilityLabel("\(item.appName), \(item.displayTitle)")
        .accessibilityHint(L10n.string("windowSwitcher.item.focus.help", "Auswählen, um dieses Fenster zu aktivieren."))
    }

    private var itemBackground: AnyShapeStyle {
        isSelected ? AnyShapeStyle(.selection.opacity(0.36)) : AnyShapeStyle(Color.primary.opacity(0.065))
    }

    private var borderStyle: AnyShapeStyle {
        isSelected ? AnyShapeStyle(Color.accentColor) : AnyShapeStyle(Color.primary.opacity(0.08))
    }
}

struct WindowSwitcherItemTitle: View {
    let item: WindowSwitcherPresentationItem
    var alignment: HorizontalAlignment = .leading
    var titleFont: Font = .system(size: 13, weight: .semibold)
    var subtitleFont: Font = .system(size: 11.5, weight: .medium)

    var body: some View {
        VStack(alignment: alignment, spacing: 2) {
            Text(item.displayTitle)
                .font(titleFont)
                .lineLimit(1)

            HStack(spacing: 5) {
                Text(item.appName)
                    .lineLimit(1)
                WindowSwitcherBadges(item: item)
            }
            .font(subtitleFont)
            .foregroundStyle(.secondary)
            .accessibilityElement(children: .combine)
        }
    }
}
