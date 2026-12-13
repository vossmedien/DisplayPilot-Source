import SwiftUI

extension ClipboardShelfCard {
    func cardHeader(accentColor: Color?) -> some View {
        HStack(spacing: 6) {
            headerSourceIcon
            VStack(alignment: .leading, spacing: 2) {
                if cell.item.hasCustomName {
                    Text(cell.item.title)
                        .font(.system(size: 12.5))
                        .foregroundStyle(.primary)
                        .lineLimit(2)
                        .help(cell.item.title)
                }
                Text(showsSourceApplication ? sourceApplicationLabel : contentKindTitle)
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .help(sourceApplicationHelp)
            }
            .layoutPriority(1)
            Spacer(minLength: 4)
            if !cell.item.hasCustomName { copiedAtLabel }
        }
        .padding(.horizontal, 12)
        .frame(width: cardWidth, height: cell.item.hasCustomName ? 58 : 34)
        .background((accentColor ?? Color.primary).opacity(accentColor == nil ? 0.035 : 0.065))
    }

    @ViewBuilder
    private var headerSourceIcon: some View {
        if showsSourceApplication,
           let applicationIcon = AppIconCache.shared.resolvedIcon(
            for: cell.item.sourceBundleIdentifier
           ) {
            Image(nsImage: applicationIcon)
                .resizable()
                .scaledToFit()
                .frame(width: 16, height: 16)
        } else if showsSourceApplication,
                  let descriptor = ClipboardSourceIconDescriptor.resolve(
                    bundleIdentifier: cell.item.sourceBundleIdentifier
                  ) {
            Image(systemName: descriptor.systemImage)
                .font(.system(size: 11))
                .foregroundStyle(descriptor.tint)
                .frame(width: 16, height: 16)
        } else if showsSourceApplication {
            AppIconView(
                bundleIdentifier: cell.item.sourceBundleIdentifier,
                size: 16,
                fallbackSystemImage: icon
            )
        } else {
            Image(systemName: icon)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .frame(width: 16, height: 16)
        }
    }

    private var sourceApplicationHelp: String {
        guard showsSourceApplication else { return contentKindTitle }
        var components = [sourceApplicationLabel]
        if !cell.item.sourceConfidence.isVerifiedForPresentation {
            components.append(cell.item.sourceConfidence.localizedPresentationDetail)
        }
        return components.joined(separator: "\n")
    }

    var cardPreview: some View {
        GeometryReader { geometry in
            ZStack(alignment: .topLeading) {
                Color.clear
                if let image = cell.previewImage {
                    visualPreview(image)
                } else {
                    ClipboardShelfSemanticPreview(
                        item: cell.item,
                        style: style,
                        title: contentKindTitle,
                        icon: icon
                    )
                }
            }
            .frame(width: geometry.size.width, height: geometry.size.height)
            .clipped()
        }
        .frame(width: cardWidth)
    }

    @ViewBuilder
    private func visualPreview(_ image: CGImage) -> some View {
        ZStack {
            if cell.item.visualPreviewKind == .video {
                Image(decorative: image, scale: 1)
                    .resizable()
                    .scaledToFill()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .clipped()
                    .overlay(.black.opacity(0.08))
            } else if cell.item.visualPreviewKind == .webpage {
                Color.black.opacity(0.92)
                Image(decorative: image, scale: 1)
                    .resizable()
                    .scaledToFit()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .clipped()
                    .overlay(.black.opacity(0.04))
            } else {
                Image(decorative: image, scale: 1)
                    .resizable()
                    .scaledToFit()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .padding(8)
            }
            if cell.item.visualPreviewKind == .video {
                Image(systemName: "play.fill")
                    .font(.system(size: 16))
                    .foregroundStyle(.white)
                    .frame(width: 36, height: 36)
                    .background(.black.opacity(0.64), in: Circle())
                    .shadow(color: .black.opacity(0.24), radius: 8, y: 2)
            } else if cell.item.visualPreviewKind == .webpage {
                Label(
                    cell.item.contentMetrics.linkHost ?? L10n.string("clipboard.kind.link", "Link"),
                    systemImage: "globe"
                )
                .font(.caption2)
                .lineLimit(1)
                .foregroundStyle(.white)
                .padding(.horizontal, 8)
                .frame(height: 24)
                .background(.black.opacity(0.62), in: Capsule())
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
                .padding(10)
            }
        }
    }

    private var icon: String {
        if cell.item.isSnippet { return "text.quote" }
        return switch cell.item.kind {
        case .text: "text.alignleft"
        case .richText: "textformat"
        case .link: "link"
        case .image: "photo"
        case .color: "paintpalette"
        case .files: "doc.on.doc"
        case .pdf: "doc.richtext"
        case .mixed: "square.stack.3d.up"
        case .unknown: "doc"
        }
    }

    private var contentKindTitle: String {
        cell.item.isSnippet
            ? L10n.string("clipboard.shelf.snippet.kind", "Snippet")
            : cell.item.kind.localizedTitle
    }

}
