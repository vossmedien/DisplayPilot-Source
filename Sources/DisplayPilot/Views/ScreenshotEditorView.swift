import CoreGraphics
import SwiftUI

struct ScreenshotEditorView: View {
    @ObservedObject var store: ScreenshotEditorStore
    var imageScale: CGFloat = 1
    let onCopy: () -> Void
    let onSave: () -> Void
    let onDelete: () -> Void
    var onDoneEditing: (() -> Void)? = nil

    @FocusState var isEditingText: Bool
    @State var canvasGestureActive = false
    @State var dragStart: ScreenshotNormalizedPoint?
    @State var dragEnd: ScreenshotNormalizedPoint?
    @State var dragPoints: [ScreenshotNormalizedPoint] = []
    @State var movingElementID: UUID?
    @State var moveStartPoint: CGPoint?
    @State var lastTextPress: (id: UUID, time: Date)?
    @State var visibleCenter = ScreenshotNormalizedPoint(x: 0.5, y: 0.5)

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            tools
            Divider()
            editor
            if let error = store.error {
                StatusMessageView(message: error, style: .error)
                    .padding(.horizontal, 16)
                    .padding(.bottom, 8)
            }
            Divider()
            footer
        }
        .background(.ultraThinMaterial)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(.white.opacity(0.2), lineWidth: 1)
        }
        .shadow(color: .black.opacity(0.28), radius: 28, y: 14)
        .onChange(of: store.editingTextID) { _, id in
            guard id != nil else { return }
            focusTextEntry()
        }
    }

    private var header: some View {
        HStack(spacing: 12) {
            Image(systemName: "photo.badge.checkmark")
                .font(.title2.weight(.semibold))
                .allowsHitTesting(false)
                .accessibilityIdentifier("screenshot-editor")
            VStack(alignment: .leading, spacing: 2) {
                Text(L10n.string("screenshot.editor.title", "Screenshot-Vorschau"))
                    .font(.headline)
                Text("\(store.originalImage.width) × \(store.originalImage.height) px")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            .allowsHitTesting(false)
            Spacer()
            Button { store.undo() } label: { Image(systemName: "arrow.uturn.backward") }
                .disabled(!store.canUndo || store.isRendering || store.isProcessingImage)
                .help(L10n.screenshotShortcutHelp(L10n.string("common.undo", "Rückgängig"), keys: "⌘Z"))
                .accessibilityIdentifier("screenshot-editor-undo")
            Button { store.redo() } label: { Image(systemName: "arrow.uturn.forward") }
                .disabled(!store.canRedo || store.isRendering || store.isProcessingImage)
                .help(L10n.screenshotShortcutHelp(L10n.string("common.redo", "Wiederholen"), keys: "⇧⌘Z"))
                .accessibilityIdentifier("screenshot-editor-redo")
            Button(L10n.string("common.reset", "Zurücksetzen")) { store.reset() }
                .disabled(store.isRendering)
            Button(action: onDelete) {
                Image(systemName: "xmark")
            }
            .keyboardShortcut(.cancelAction)
            .disabled(store.isRendering)
            .help(L10n.screenshotShortcutHelp(L10n.string("common.close", "Schließen"), keys: "Esc"))
            .accessibilityLabel(L10n.string("common.close", "Schließen"))
            .accessibilityIdentifier("screenshot-editor-close")
        }
        .padding(.horizontal, 18)
        .frame(height: 64)
        .background(WindowDragArea())
    }

    private var tools: some View {
        VStack(spacing: 8) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(ScreenshotAnnotationTool.allCases) { tool in
                        Button {
                            store.selectedTool = tool
                            if tool != .select { store.select(nil) }
                        } label: {
                            Label(tool.title, systemImage: tool.systemImage)
                                .lineLimit(1)
                        }
                        .buttonStyle(.bordered)
                        .tint(store.selectedTool == tool ? .accentColor : nil)
                        .accessibilityAddTraits(store.selectedTool == tool ? .isSelected : [])
                        .accessibilityIdentifier("screenshot-editor-tool-\(tool.rawValue)")
                    }
                }
            }
            HStack(spacing: 12) {
                toolOptions
                Spacer(minLength: 8)
                Picker(
                    L10n.string("screenshot.editor.background", "Hintergrund"),
                    selection: Binding(
                        get: { store.background },
                        set: { store.setBackground($0) }
                    )
                ) {
                    Text(L10n.string("screenshot.editor.background.none", "Keiner")).tag(ScreenshotBackgroundStyle.none)
                    Text(L10n.string("screenshot.editor.background.light", "Hell")).tag(ScreenshotBackgroundStyle.light)
                    Text(L10n.string("screenshot.editor.background.dark", "Dunkel")).tag(ScreenshotBackgroundStyle.dark)
                    Text(L10n.string("screenshot.editor.background.accent", "Akzent")).tag(ScreenshotBackgroundStyle.accent)
                }
                .frame(width: 190)
                Toggle(
                    L10n.string("screenshot.editor.shadow", "Schatten"),
                    isOn: Binding(get: { store.addsShadow }, set: { store.setShadow($0) })
                )
                .toggleStyle(.checkbox)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
    }

    // Same native point scale as ScreenshotQuickActionsView: entering or leaving
    // editing must not refit (and visibly zoom) the capture. Large captures scroll.
    private var editor: some View {
        let size = Self.displaySize(of: store.originalImage, scale: imageScale)
        return GeometryReader { viewport in
            ScrollView([.horizontal, .vertical]) {
                ZStack {
                    Image(decorative: store.originalImage, scale: max(imageScale, 1), orientation: .up)
                    annotationCanvas(size: size)
                }
                .frame(width: size.width, height: size.height)
                .contentShape(Rectangle())
                .gesture(dragGesture(size: size))
                .accessibilityIdentifier("screenshot-editor-canvas")
                .frame(minWidth: viewport.size.width, minHeight: viewport.size.height)
            }
            .onScrollGeometryChange(for: CGRect.self, of: \.visibleRect) { _, visible in
                visibleCenter = Self.visibleCenter(of: visible, canvas: size)
            }
        }
        .background(Color.black.opacity(0.16))
        .frame(minHeight: 360)
    }

    /// Normalized canvas point at the middle of the scroll view's visible rect, so new
    /// text lands where the user is looking. A canvas smaller than the viewport is
    /// centered in the scroll content and maps to its own middle.
    static func visibleCenter(of visible: CGRect, canvas size: CGSize) -> ScreenshotNormalizedPoint {
        let origin = CGPoint(x: max(visible.width - size.width, 0) / 2, y: max(visible.height - size.height, 0) / 2)
        return ScreenshotNormalizedPoint(CGPoint(
            x: (visible.midX - origin.x) / max(size.width, 1),
            y: (visible.midY - origin.y) / max(size.height, 1)
        ))
    }

    func normalized(_ point: CGPoint, size: CGSize) -> ScreenshotNormalizedPoint {
        .init(x: point.x / max(size.width, 1), y: point.y / max(size.height, 1))
    }

    /// The text row appears in the same update as the state change, so focus is
    /// requested once the field exists.
    func focusTextEntry() {
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(60))
            isEditingText = true
        }
    }
}
