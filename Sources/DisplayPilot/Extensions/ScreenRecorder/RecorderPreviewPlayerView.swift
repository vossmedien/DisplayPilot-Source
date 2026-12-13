@preconcurrency import AVFoundation
import AppKit
import SwiftUI

/// A control-free preview surface for the Recorder editor. Playback and
/// scrubbing intentionally stay in DisplayPilot's own toolbar below the video,
/// so AVKit does not add a second control hierarchy over the project preview.
struct RecorderPreviewPlayerView: NSViewRepresentable {
    let player: AVPlayer

    func makeNSView(context: Context) -> RecorderPreviewPlayerNSView {
        let view = RecorderPreviewPlayerNSView()
        view.player = player
        return view
    }

    func updateNSView(_ nsView: RecorderPreviewPlayerNSView, context: Context) {
        if nsView.player !== player {
            nsView.player = player
        }
    }
}

@MainActor
final class RecorderPreviewPlayerNSView: NSView {
    override func makeBackingLayer() -> CALayer {
        AVPlayerLayer()
    }

    var player: AVPlayer? {
        get { playerLayer?.player }
        set { playerLayer?.player = newValue }
    }

    private var playerLayer: AVPlayerLayer? {
        layer as? AVPlayerLayer
    }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        playerLayer?.videoGravity = .resizeAspect
        playerLayer?.backgroundColor = NSColor.black.cgColor
        setAccessibilityElement(true)
        setAccessibilityRole(.group)
        setAccessibilityLabel(L10n.string("recorder.preview.accessibility", "Videovorschau"))
    }

    convenience init() {
        self.init(frame: .zero)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        nil
    }
}
