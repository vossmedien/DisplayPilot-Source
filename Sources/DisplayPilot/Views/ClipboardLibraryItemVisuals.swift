import CoreGraphics
import SwiftUI

enum ClipboardLibraryVisualPreviewState {
    case loading
    case image(CGImage)
    case unavailable
}

struct ClipboardLibraryItemPreview: View {
    let item: ClipboardShelfPresentationItem
    let previewState: ClipboardLibraryVisualPreviewState

    @ViewBuilder
    var body: some View {
        if case .color = item.previewStyle {
            ClipboardShelfSemanticPreview(
                item: item,
                style: .compact,
                title: item.kind.localizedTitle,
                icon: item.kind.systemImage
            )
            .frame(maxWidth: .infinity, minHeight: 64, maxHeight: 92)
            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
        } else if item.visualPreviewKind != nil {
            ZStack {
                Color.black.opacity(0.16)
                switch previewState {
                case .image(let image):
                    Image(decorative: image, scale: 1)
                        .resizable()
                        .scaledToFit()
                        .padding(5)
                case .loading:
                    ProgressView()
                        .controlSize(.small)
                case .unavailable:
                    Label(
                        L10n.string(
                            "clipboard.library.preview.unavailable",
                            "Vorschau nicht verfügbar"
                        ),
                        systemImage: item.kind.systemImage
                    )
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }
                if case .image = previewState, item.visualPreviewKind == .video {
                    Image(systemName: "play.fill")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 34, height: 34)
                        .background(.black.opacity(0.62), in: Circle())
                }
            }
            .frame(maxWidth: .infinity, minHeight: 64, maxHeight: 92)
            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            .accessibilityLabel(previewAccessibilityLabel)
        } else {
            Text(item.previewText.isEmpty ? item.kind.localizedTitle : item.previewText)
                .font(.callout)
                .foregroundStyle(item.previewText.isEmpty ? .secondary : .primary)
                .lineLimit(4)
                .frame(maxWidth: .infinity, minHeight: 64, alignment: .topLeading)
                .textSelection(.enabled)
        }
    }

    private var previewAccessibilityLabel: String {
        if case .unavailable = previewState {
            return L10n.string(
                "clipboard.library.preview.unavailable",
                "Vorschau nicht verfügbar"
            )
        }
        return item.kind.localizedTitle
    }
}

struct ClipboardLibrarySourceIcon: View {
    let item: ClipboardShelfPresentationItem

    @ViewBuilder
    var body: some View {
        if let applicationIcon = AppIconCache.shared.resolvedIcon(
            for: item.sourceBundleIdentifier
        ) {
            Image(nsImage: applicationIcon)
                .resizable()
                .scaledToFit()
                .frame(width: 28, height: 28)
                .shadow(color: .black.opacity(0.12), radius: 2, y: 1)
        } else if let descriptor = ClipboardSourceIconDescriptor.resolve(
            bundleIdentifier: item.sourceBundleIdentifier
        ) {
            Image(systemName: descriptor.systemImage)
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundStyle(descriptor.tint)
                .frame(width: 24, height: 24)
                .background(
                    descriptor.tint.opacity(0.14),
                    in: RoundedRectangle(cornerRadius: 6, style: .continuous)
                )
        } else {
            AppIconView(bundleIdentifier: item.sourceBundleIdentifier, size: 24)
        }
    }
}
