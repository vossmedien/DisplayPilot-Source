import AppKit
import Combine
import SwiftUI

@MainActor
final class ImageReferenceWindowController: NSObject, NSWindowDelegate {
    private let item: ImageReferenceItem
    private let imagePanel: ImageReferencePanel
    private let toolbarPanel: ImageReferencePanel
    private var subscriptions = Set<AnyCancellable>()
    private var isPositioning = false
    private let toolbarHeight: CGFloat = 78

    init(item: ImageReferenceItem, coordinator: ImageReferenceCoordinator) {
        self.item = item
        imagePanel = ImageReferencePanel(
            contentRect: .init(x: 0, y: 0, width: 420, height: 280),
            styleMask: [.borderless, .resizable, .nonactivatingPanel], backing: .buffered, defer: false
        )
        toolbarPanel = ImageReferencePanel(
            contentRect: .init(x: 0, y: 0, width: 420, height: toolbarHeight),
            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false
        )
        super.init()
        for panel in [imagePanel, toolbarPanel] {
            panel.level = .floating
            panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
            panel.isOpaque = false
            panel.backgroundColor = .clear
            panel.hasShadow = true
            panel.hidesOnDeactivate = false
            panel.isReleasedWhenClosed = false
            panel.isMovableByWindowBackground = true
            panel.delegate = self
            panel.sharingType = .none
        }
        imagePanel.title = item.title
        toolbarPanel.title = L10n.string("image.reference.controls", "Bildreferenz-Steuerung")
        imagePanel.contentAspectRatio = .init(width: item.image.width, height: item.image.height)
        imagePanel.minSize = .init(width: 160, height: 100)
        let canvas = NSHostingView(rootView: ImageReferenceCanvas(item: item))
        let toolbar = NSHostingView(rootView: ImageReferenceToolbar(item: item, coordinator: coordinator)
            .frame(maxWidth: .infinity, maxHeight: .infinity))
        // AppKit owns both frames. Intrinsic window resizing would fight the
        // toolbar alignment when zooming or adding comparison controls.
        canvas.sizingOptions = []
        toolbar.sizingOptions = []
        imagePanel.contentView = canvas
        toolbarPanel.contentView = toolbar
        item.$opacity.sink { [weak self] value in self?.imagePanel.alphaValue = value }.store(in: &subscriptions)
        item.$clicksPassThrough.sink { [weak self] value in
            self?.imagePanel.ignoresMouseEvents = value
        }.store(in: &subscriptions)
    }

    func positionInitially(index: Int) {
        let screen = NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main
        let visible = screen?.visibleFrame ?? .init(x: 0, y: 0, width: 1280, height: 800)
        let ratio = CGFloat(item.image.width) / CGFloat(item.image.height)
        let width = min(420, visible.width * 0.55, (visible.height - 150) * ratio)
        let size = CGSize(width: width, height: width / ratio)
        let offset = CGFloat(index % 5) * 28
        imagePanel.setFrame(.init(
            x: visible.maxX - max(size.width, 420) - 30 - offset,
            y: visible.maxY - size.height - 30 - offset,
            width: size.width, height: size.height
        ), display: true)
        alignToolbar()
    }

    func show() { imagePanel.orderFront(nil); toolbarPanel.orderFront(nil) }
    func hide() { imagePanel.orderOut(nil); toolbarPanel.orderOut(nil) }
    func close() {
        subscriptions.removeAll()
        imagePanel.delegate = nil
        toolbarPanel.delegate = nil
        imagePanel.contentView = nil
        toolbarPanel.contentView = nil
        imagePanel.close()
        toolbarPanel.close()
    }

    func zoom(by factor: CGFloat) {
        let visible = imagePanel.screen?.visibleFrame ?? NSScreen.main?.visibleFrame ?? imagePanel.frame
        let current = imagePanel.frame
        let bounded = min(factor, visible.width / current.width, (visible.height - toolbarHeight) / current.height)
        let width = max(160, current.width * bounded)
        let height = width * CGFloat(item.image.height) / CGFloat(item.image.width)
        imagePanel.setFrame(.init(x: current.minX, y: current.maxY - height, width: width, height: height), display: true)
        alignToolbar()
    }

    func windowDidMove(_ notification: Notification) {
        guard !isPositioning else { return }
        if notification.object as? NSWindow === toolbarPanel {
            isPositioning = true
            imagePanel.setFrameOrigin(.init(x: toolbarPanel.frame.minX, y: toolbarPanel.frame.maxY + 6))
            isPositioning = false
        } else { alignToolbar() }
    }

    func windowDidResize(_ notification: Notification) { alignToolbar() }

    private func alignToolbar() {
        guard !isPositioning else { return }
        isPositioning = true
        defer { isPositioning = false }
        let frame = imagePanel.frame
        let visible = imagePanel.screen?.visibleFrame ?? NSScreen.main?.visibleFrame ?? frame
        let width = min(max(frame.width, 420), visible.width - 16)
        let x = min(max(frame.minX, visible.minX + 8), visible.maxX - width - 8)
        let below = frame.minY - toolbarHeight - 6
        let y = below >= visible.minY ? below : min(frame.maxY + 6, visible.maxY - toolbarHeight)
        toolbarPanel.setFrame(.init(x: x, y: y, width: width, height: toolbarHeight), display: true)
    }
}

private final class ImageReferencePanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

private struct ImageReferenceCanvas: View {
    @ObservedObject var item: ImageReferenceItem

    var body: some View {
        Image(decorative: item.visibleImage, scale: 1, orientation: .up)
            .resizable().scaledToFit()
            .offset(item.showsComparison ? item.comparisonOffset : .zero)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .clipped()
            .background(.regularMaterial)
            .clipShape(RoundedRectangle(cornerRadius: 8))
            .allowsHitTesting(false)
            .accessibilityLabel(item.title)
            .accessibilityIdentifier("image-reference-canvas")
    }
}
