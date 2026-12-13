import AppKit
import AVKit
import SwiftUI

struct ClipboardShelfPreviewOverlay: View {
    @ObservedObject var cell: ClipboardShelfCellModel
    @ObservedObject var store: ClipboardShelfStore
    @State private var fullText: String?
    @State private var fullImage: CGImage?
    @State private var videoPlayer: AVPlayer?
    @State private var isLoading = true
    @State private var imageScale: CGFloat = 1
    @State private var imageScaleAtGestureStart: CGFloat = 1

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider().opacity(0.45)
            inspectorContent
            Divider().opacity(0.35)
            footer
        }
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .stroke(.white.opacity(0.2), lineWidth: 1)
        }
        .shadow(color: .black.opacity(0.24), radius: 16, y: 5)
        .accessibilityElement(children: .contain)
        .task(id: cell.id) { await loadFullContent() }
        .onDisappear {
            videoPlayer?.pause()
            videoPlayer = nil
        }
    }

    private var header: some View {
        HStack(spacing: 9) {
            ClipboardShelfSourceIcon(
                bundleIdentifier: cell.item.sourceBundleIdentifier,
                applicationName: cell.item.sourceApplicationName,
                confidence: cell.item.sourceConfidence
            )
            VStack(alignment: .leading, spacing: 2) {
                Text(cell.item.title)
                    .font(.headline)
                    .lineLimit(1)
                HStack(spacing: 4) {
                    Text(cell.item.sourceApplicationName
                         ?? L10n.string("clipboard.source.unknown", "Unbekannte App"))
                        .lineLimit(1)
                    if cell.item.sourceApplicationName != nil,
                       !cell.item.sourceConfidence.isVerifiedForPresentation {
                        Image(systemName: "questionmark.circle")
                            .help(cell.item.sourceConfidence.localizedPresentationDetail)
                    }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
                ClipboardSourceURLButton(sourceURL: cell.item.sourceWebURL) {
                    store.openSourceWebsite(itemID: cell.id)
                }
            }
            Spacer(minLength: 8)
            Text(cell.item.copiedAt.formatted(.relative(presentation: .named)))
                .font(.caption)
                .foregroundStyle(.secondary)
            Button {
                store.closePreview()
            } label: {
                Image(systemName: "xmark")
                    .frame(width: 24, height: 24)
            }
            .buttonStyle(.plain)
            .keyboardShortcut(.escape, modifiers: [])
            .help(L10n.string("clipboard.shelf.preview.close", "Vorschau schließen (Leertaste)"))
            .accessibilityLabel(L10n.string("clipboard.shelf.preview.close", "Vorschau schließen (Leertaste)"))
        }
        .padding(.horizontal, 14)
        .frame(height: cell.item.sourceWebURL == nil ? 48 : 66)
    }

    @ViewBuilder
    private var inspectorContent: some View {
        if isLoading {
            ProgressView()
                .controlSize(.small)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if let videoPlayer {
            VideoPlayer(player: videoPlayer)
                .background(.black)
                .accessibilityLabel(L10n.string("clipboard.shelf.preview.video", "Videovorschau"))
        } else if cell.item.kind == .color, let payload = cell.item.colorPayload {
            ClipboardShelfColorInspector(payload: payload, store: store)
        } else if let fullImage {
            imageInspector(fullImage)
        } else if let fullText, !fullText.isEmpty {
            ClipboardInspectorSelectableTextView(
                text: fullText,
                onCopySelection: { selection in
                    store.copyInspectorSelection(
                        selection,
                        title: L10n.string("clipboard.shelf.inspector.selection", "Auswahl aus Vorschau"),
                        itemID: cell.id
                    )
                }
            )
            .accessibilityLabel(L10n.string(
                "clipboard.shelf.inspector.text",
                "Vollständiger, auswählbarer Inhalt"
            ))
        } else {
            ContentUnavailableView(cell.item.kind.localizedTitle, systemImage: icon)
        }
    }

    private func imageInspector(_ image: CGImage) -> some View {
        GeometryReader { geometry in
            let availableWidth = max(geometry.size.width - 36, 1)
            let availableHeight = max(geometry.size.height - 36, 1)
            let sourceWidth = CGFloat(image.width)
            let sourceHeight = CGFloat(image.height)
            let fitScale = min(availableWidth / sourceWidth, availableHeight / sourceHeight, 1)
            let displayedWidth = max(sourceWidth * fitScale * imageScale, 1)
            let displayedHeight = max(sourceHeight * fitScale * imageScale, 1)
            ScrollView([.horizontal, .vertical]) {
                Image(decorative: image, scale: 1)
                    .resizable()
                    .interpolation(.high)
                    .frame(width: displayedWidth, height: displayedHeight)
                    .padding(18)
                    .frame(
                        minWidth: geometry.size.width,
                        minHeight: geometry.size.height,
                        alignment: .center
                    )
                    .gesture(
                        MagnifyGesture()
                            .onChanged { value in
                                imageScale = clampedImageScale(
                                    imageScaleAtGestureStart * value.magnification
                                )
                            }
                            .onEnded { _ in imageScaleAtGestureStart = imageScale }
                    )
            }
        }
        .background(.black.opacity(0.12))
    }

    private var footer: some View {
        HStack(spacing: 10) {
            ClipboardContentMetricsView(kind: cell.item.kind, metrics: cell.item.contentMetrics)
                .font(.caption)
                .foregroundStyle(.secondary)
            if fullImage != nil {
                Button {
                    setImageScale(imageScale / 1.25)
                } label: {
                    Image(systemName: "minus.magnifyingglass")
                }
                .help(L10n.string("clipboard.shelf.inspector.zoomOut", "Verkleinern"))
                Button {
                    setImageScale(1)
                } label: {
                    Text("\(Int((imageScale * 100).rounded())) %")
                        .monospacedDigit()
                }
                .help(L10n.string("clipboard.shelf.inspector.zoomReset", "An Ansicht anpassen"))
                Button {
                    setImageScale(imageScale * 1.25)
                } label: {
                    Image(systemName: "plus.magnifyingglass")
                }
                .help(L10n.string("clipboard.shelf.inspector.zoomIn", "Vergrößern"))
            }
            Spacer()
            Button {
                store.commit(itemID: cell.id, asPlainText: true, copyOnly: true)
            } label: {
                Label(L10n.string("clipboard.library.item.copyPlain", "Als reinen Text kopieren"), systemImage: "textformat")
            }
            .disabled(cell.item.kind == .image)
            Button {
                store.commit(itemID: cell.id, copyOnly: true)
            } label: {
                Label(L10n.string("clipboard.shelf.inspector.copyAll", "Alles kopieren"), systemImage: "doc.on.doc")
            }
            .keyboardShortcut(.return, modifiers: .command)
        }
        .controlSize(.small)
        .padding(.horizontal, 14)
        .frame(height: 46)
    }

    private func loadFullContent() async {
        isLoading = true
        imageScale = 1
        imageScaleAtGestureStart = 1
        videoPlayer?.pause()
        videoPlayer = store.localVideoPreviewURL(itemID: cell.id).map(AVPlayer.init(url:))
        async let text = store.fullInspectorText(itemID: cell.id)
        async let image = store.fullInspectorImage(itemID: cell.id)
        fullText = await text
        fullImage = await image
        isLoading = false
    }

    private func clampedImageScale(_ value: CGFloat) -> CGFloat {
        min(max(value, 0.25), 6)
    }

    private func setImageScale(_ value: CGFloat) {
        imageScale = clampedImageScale(value)
        imageScaleAtGestureStart = imageScale
    }

    private var icon: String {
        switch cell.item.kind {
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
}
