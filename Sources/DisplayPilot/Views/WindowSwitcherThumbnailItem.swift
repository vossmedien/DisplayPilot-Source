import SwiftUI

struct WindowSwitcherThumbnailItem: View {
    let item: WindowSwitcherPresentationItem
    @ObservedObject private var previewCell: WindowSwitcherPreviewCellModel
    let isSelected: Bool
    let layout: WindowSwitcherThumbnailLayout

    init(item: WindowSwitcherPresentationItem, isSelected: Bool, layout: WindowSwitcherThumbnailLayout) {
        self.item = item
        self.previewCell = item.previewCell
        self.isSelected = isSelected
        self.layout = layout
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ZStack {
                RoundedRectangle(cornerRadius: layout.previewCornerRadius, style: .continuous)
                    .fill(.black.opacity(0.16))

                if let privacyProtectionMode = item.privacyProtectionMode {
                    WindowSwitcherProtectedPreview(
                        mode: privacyProtectionMode,
                        bundleIdentifier: item.bundleIdentifier,
                        iconSize: layout.fallbackIconSize
                    )
                } else if let preview = previewCell.preview {
                    Image(nsImage: preview)
                        .resizable()
                        .scaledToFill()
                } else {
                    AppIconView(bundleIdentifier: item.bundleIdentifier, size: layout.fallbackIconSize)
                    VStack {
                        Spacer()
                        WindowSwitcherPreviewBadge(state: previewCell.state)
                    }
                    .padding(.bottom, 8)
                }
            }
            .frame(width: previewSize.width, height: previewSize.height)
            .clipShape(RoundedRectangle(cornerRadius: layout.previewCornerRadius, style: .continuous))
            .overlay(alignment: .topLeading) {
                if previewCell.preview != nil, item.privacyProtectionMode == nil {
                    WindowSwitcherAppIconBadge(
                        bundleIdentifier: item.bundleIdentifier,
                        size: layout.appIconBadgeSize
                    )
                    .padding(layout.appIconBadgeInset)
                }
            }
            .frame(maxWidth: .infinity, alignment: .center)

            WindowSwitcherItemTitle(
                item: item,
                titleFont: .system(size: layout.titleFontSize, weight: .semibold),
                subtitleFont: .system(size: layout.subtitleFontSize, weight: .medium)
            )
        }
        .padding(layout.itemPadding)
        .frame(
            width: layout.itemWidth(for: item),
            height: layout.itemHeight(for: item)
        )
        .background(itemBackground, in: RoundedRectangle(cornerRadius: layout.itemCornerRadius, style: .continuous))
        .overlay(itemBorder)
        .contentShape(RoundedRectangle(cornerRadius: layout.itemCornerRadius, style: .continuous))
        .help(itemHelp)
        .accessibilityLabel(itemAccessibilityLabel)
        .accessibilityHint(L10n.string("windowSwitcher.item.focus.help", "Auswählen, um dieses Fenster zu aktivieren."))
    }

    private var itemBackground: AnyShapeStyle {
        isSelected ? AnyShapeStyle(.selection.opacity(0.36)) : AnyShapeStyle(Color.primary.opacity(0.065))
    }

    private var previewSize: CGSize {
        layout.previewSize(for: item)
    }

    private var itemBorder: some View {
        RoundedRectangle(cornerRadius: layout.itemCornerRadius, style: .continuous)
            .stroke(borderStyle, lineWidth: isSelected ? 2 : 1)
    }

    private var borderStyle: AnyShapeStyle {
        isSelected ? AnyShapeStyle(Color.accentColor) : AnyShapeStyle(Color.primary.opacity(0.10))
    }

    private var itemHelp: String {
        let focusHelp = L10n.format("windowSwitcher.item.help", "%@ von %@ fokussieren", item.displayTitle, item.appName)
        guard let previewDetail = previewCell.state.fallbackDetail else { return focusHelp }
        return "\(focusHelp) \(previewDetail)"
    }

    private var itemAccessibilityLabel: String {
        let identity = "\(item.appName), \(item.displayTitle)"
        guard let previewDetail = previewCell.state.fallbackDetail else { return identity }
        return "\(identity), \(previewDetail)"
    }
}

private struct WindowSwitcherProtectedPreview: View {
    let mode: PrivacyProtectionMode
    let bundleIdentifier: String?
    let iconSize: CGFloat

    var body: some View {
        ZStack {
            if mode == .blurred {
                Rectangle()
                    .fill(.ultraThinMaterial)
                Image(systemName: "eye.slash.fill")
                    .font(.system(size: max(iconSize * 0.72, 22), weight: .semibold))
                    .foregroundStyle(.secondary)
            } else {
                AppIconView(bundleIdentifier: bundleIdentifier, size: iconSize)
                Image(systemName: "lock.fill")
                    .font(.caption.weight(.bold))
                    .padding(6)
                    .background(.regularMaterial, in: Circle())
                    .offset(x: iconSize * 0.38, y: iconSize * 0.38)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(
            L10n.string(
                "privacyGuard.protectedPreview.accessibility",
                "Geschützte Fenstervorschau"
            )
        )
    }
}

struct WindowSwitcherAppIconBadge: View {
    let bundleIdentifier: String?
    let size: CGFloat

    var body: some View {
        AppIconView(bundleIdentifier: bundleIdentifier, size: size)
            .padding(5)
            .fixedSize()
            .background(Color(nsColor: .windowBackgroundColor).opacity(0.90), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .stroke(.white.opacity(0.28), lineWidth: 1)
            }
            .shadow(color: .black.opacity(0.18), radius: 3, x: 0, y: 1)
            .accessibilityHidden(true)
    }
}
