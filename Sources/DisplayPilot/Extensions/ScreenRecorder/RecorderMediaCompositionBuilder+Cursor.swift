@preconcurrency import AVFoundation
import AppKit
import CoreMedia
import Foundation
import QuartzCore
import RecorderCore

extension RecorderMediaCompositionBuilder {
    private struct CaptionCue {
        var startMs: Int64
        var endMs: Int64
        var text: String
    }

    func makeOverlayToolIfNeeded(
        document: RecorderProjectDocument,
        renderSize: CGSize,
        durationMs: Int64,
        burnsInCaptions: Bool
    ) -> AVVideoCompositionCoreAnimationTool? {
        guard durationMs > 0 else { return nil }
        let parent = CALayer()
        parent.frame = CGRect(origin: .zero, size: renderSize)
        parent.isGeometryFlipped = true
        let screenMetadata = document.manifest.timeline.tracks
            .first(where: { $0.type == .screen })?.metadata ?? [:]
        let canvasPresentation = RecorderResolvedCanvasPresentation(metadata: screenMetadata)
        parent.backgroundColor = Self.canvasColor(canvasPresentation.background).cgColor
        let videoLayer = CALayer()
        let inset = min(renderSize.width, renderSize.height) * CGFloat(canvasPresentation.paddingFraction)
        let videoFrame = parent.bounds.insetBy(dx: inset, dy: inset)
        videoLayer.frame = videoFrame
        videoLayer.cornerRadius = min(renderSize.width, renderSize.height)
            * CGFloat(canvasPresentation.cornerRadiusFraction)
        videoLayer.masksToBounds = videoLayer.cornerRadius > 0
        if canvasPresentation.shadowStrength > 0 {
            let shadow = CALayer()
            shadow.frame = videoFrame
            shadow.backgroundColor = NSColor.black.withAlphaComponent(0.18).cgColor
            shadow.cornerRadius = videoLayer.cornerRadius
            shadow.shadowColor = NSColor.black.cgColor
            shadow.shadowOpacity = Float(canvasPresentation.shadowStrength * 0.72)
            shadow.shadowRadius = min(renderSize.width, renderSize.height) * 0.025
            shadow.shadowOffset = CGSize(width: 0, height: max(renderSize.height * 0.012, 2))
            parent.addSublayer(shadow)
        }
        parent.addSublayer(videoLayer)

        var didAddOverlay = canvasPresentation.isStyled
        if burnsInCaptions {
            didAddOverlay = addCaptionOverlays(
                document.transcript.segments,
                to: parent,
                renderSize: renderSize,
                durationMs: durationMs
            ) || didAddOverlay
        }
        didAddOverlay = addCursorOverlay(
            document: document,
            to: parent,
            renderSize: renderSize,
            durationMs: durationMs
        ) || didAddOverlay
        didAddOverlay = addProjectOverlays(
            document.recorderOverlays,
            to: parent,
            renderSize: renderSize,
            durationMs: durationMs
        ) || didAddOverlay
        guard didAddOverlay else { return nil }

        return AVVideoCompositionCoreAnimationTool(configuration: .init(
            postProcessingAsVideoLayer: videoLayer,
            containingLayer: parent
        ))
    }

    private func addProjectOverlays(
        _ overlays: [RecorderOverlayClip],
        to parent: CALayer,
        renderSize: CGSize,
        durationMs: Int64
    ) -> Bool {
        let valid = overlays.filter {
            $0.startMs >= 0 && $0.durationMs > 0 && $0.startMs + $0.durationMs <= durationMs
        }
        guard !valid.isEmpty else { return false }

        for overlay in valid {
            let isTitle = overlay.kind == .title
            let width = renderSize.width * (isTitle ? 0.72 : 0.48)
            let height = max(renderSize.height * (isTitle ? 0.13 : 0.10), isTitle ? 72 : 56)
            let center = CGPoint(
                x: renderSize.width * CGFloat(overlay.positionX),
                y: renderSize.height * CGFloat(overlay.positionY)
            )
            let container = CALayer()
            container.frame = CGRect(
                x: min(max(center.x - width / 2, 12), max(renderSize.width - width - 12, 12)),
                y: min(max(center.y - height / 2, 12), max(renderSize.height - height - 12, 12)),
                width: width,
                height: height
            )
            container.backgroundColor = (isTitle
                ? NSColor.black.withAlphaComponent(0.68)
                : NSColor.controlAccentColor.withAlphaComponent(0.88)).cgColor
            container.cornerRadius = max(renderSize.height * 0.012, 10)
            container.shadowColor = NSColor.black.cgColor
            container.shadowOpacity = 0.28
            container.shadowRadius = 5
            container.shadowOffset = CGSize(width: 0, height: 2)
            container.opacity = 0

            let textLayer = CATextLayer()
            textLayer.string = overlay.text
            textLayer.frame = container.bounds.insetBy(
                dx: max(renderSize.width * 0.014, 12),
                dy: max(renderSize.height * 0.01, 8)
            )
            textLayer.font = NSFont.systemFont(
                ofSize: min(max(renderSize.height * (isTitle ? 0.038 : 0.027), 17), isTitle ? 58 : 42),
                weight: isTitle ? .bold : .semibold
            )
            textLayer.fontSize = min(max(renderSize.height * (isTitle ? 0.038 : 0.027), 17), isTitle ? 58 : 42)
            textLayer.foregroundColor = NSColor.white.cgColor
            textLayer.alignmentMode = .center
            textLayer.isWrapped = true
            textLayer.truncationMode = .end
            textLayer.contentsScale = 2
            container.addSublayer(textLayer)

            let durationSeconds = Double(overlay.durationMs) / 1_000
            let fade = min(0.22, 0.12 / max(durationSeconds, 0.001))
            let opacity = CAKeyframeAnimation(keyPath: "opacity")
            opacity.keyTimes = [0, NSNumber(value: fade), NSNumber(value: 1 - fade), 1]
            opacity.values = [0, 1, 1, 0]
            opacity.duration = durationSeconds
            opacity.beginTime = AVCoreAnimationBeginTimeAtZero + Double(overlay.startMs) / 1_000
            opacity.calculationMode = .linear
            opacity.isRemovedOnCompletion = false
            opacity.fillMode = .both
            container.add(opacity, forKey: "displaypilot-project-overlay-opacity")
            parent.addSublayer(container)
        }
        return true
    }

    private static func canvasColor(_ background: RecorderCanvasBackground) -> NSColor {
        switch background {
        case .transparent: .black
        case .graphite: NSColor(srgbRed: 0.10, green: 0.11, blue: 0.13, alpha: 1)
        case .midnight: NSColor(srgbRed: 0.035, green: 0.055, blue: 0.10, alpha: 1)
        case .paper: NSColor(srgbRed: 0.93, green: 0.92, blue: 0.89, alpha: 1)
        case .ocean: NSColor(srgbRed: 0.055, green: 0.20, blue: 0.30, alpha: 1)
        }
    }

    private func addCursorOverlay(
        document: RecorderProjectDocument,
        to parent: CALayer,
        renderSize: CGSize,
        durationMs: Int64
    ) -> Bool {
        guard !document.cursorEvents.isEmpty else { return false }
        let metadata = document.manifest.timeline.tracks
            .first(where: { $0.type == .cursorEvents })?.metadata ?? [:]
        let presentation = RecorderCursorPresentation(metadata: metadata)
        guard presentation.isVisible else { return false }

        let haloDiameter = CGFloat(presentation.haloDiameter * presentation.scale)
        let style = presentation.style
        let cursorColors: (fill: NSColor, stroke: NSColor) = switch style {
        case "contrast", "high-contrast": (.black, .white)
        case "training": (.systemYellow, .black)
        default: (.white, .black)
        }
        let cursor = CAShapeLayer()
        cursor.bounds = CGRect(x: 0, y: 0, width: haloDiameter, height: haloDiameter)
        cursor.path = CGPath(
            ellipseIn: cursor.bounds.insetBy(dx: 5, dy: 5),
            transform: nil
        )
        cursor.fillColor = cursorColors.fill.withAlphaComponent(0.9).cgColor
        cursor.strokeColor = cursorColors.stroke.withAlphaComponent(0.75).cgColor
        cursor.lineWidth = 2
        cursor.shadowColor = NSColor.black.cgColor
        cursor.shadowOpacity = 0.35
        cursor.shadowRadius = 3
        cursor.shadowOffset = CGSize(width: 0, height: 1)
        parent.addSublayer(cursor)

        let ordered = Self.deduplicatedCursorEvents(document.cursorEvents, durationMs: durationMs)
        guard let first = ordered.first else {
            cursor.removeFromSuperlayer()
            return false
        }
        cursor.position = CGPoint(
            x: first.normalizedX * renderSize.width,
            y: first.normalizedY * renderSize.height
        )
        let position = CAKeyframeAnimation(keyPath: "position")
        position.values = ordered.map {
            NSValue(point: CGPoint(
                x: $0.normalizedX * renderSize.width,
                y: $0.normalizedY * renderSize.height
            ))
        }
        position.keyTimes = ordered.map {
            NSNumber(value: Double($0.timeMs) / Double(durationMs))
        }
        position.duration = Double(durationMs) / 1_000
        position.beginTime = AVCoreAnimationBeginTimeAtZero
        position.calculationMode = presentation.isSmoothed ? .linear : .discrete
        position.isRemovedOnCompletion = false
        position.fillMode = .both
        cursor.add(position, forKey: "displaypilot-cursor-position")

        let clicks = presentation.showsClickHighlight
            ? ordered.filter { $0.type == .primaryClick || $0.type == .secondaryClick }
            : []
        if !clicks.isEmpty {
            let pulse = CAShapeLayer()
            pulse.bounds = CGRect(x: 0, y: 0, width: haloDiameter * 1.8, height: haloDiameter * 1.8)
            pulse.path = CGPath(ellipseIn: pulse.bounds.insetBy(dx: 2, dy: 2), transform: nil)
            pulse.fillColor = NSColor.clear.cgColor
            pulse.strokeColor = NSColor.systemYellow.cgColor
            pulse.lineWidth = 4
            pulse.opacity = 0
            cursor.addSublayer(pulse)
            let opacity = CAKeyframeAnimation(keyPath: "opacity")
            var times: [NSNumber] = [0]
            var values: [NSNumber] = [0]
            for click in clicks {
                let normalized = Double(click.timeMs) / Double(durationMs)
                let end = min(normalized + 0.22 / max(Double(durationMs) / 1_000, 0.001), 1)
                times.append(NSNumber(value: normalized))
                values.append(1)
                times.append(NSNumber(value: end))
                values.append(0)
            }
            if (times.last?.doubleValue ?? 0) < 1 {
                times.append(1)
                values.append(0)
            }
            opacity.keyTimes = times
            opacity.values = values
            opacity.duration = Double(durationMs) / 1_000
            opacity.beginTime = AVCoreAnimationBeginTimeAtZero
            opacity.calculationMode = .linear
            opacity.isRemovedOnCompletion = false
            opacity.fillMode = .both
            pulse.add(opacity, forKey: "displaypilot-click-pulse")
        }
        return true
    }

    private func addCaptionOverlays(
        _ segments: [TranscriptSegment],
        to parent: CALayer,
        renderSize: CGSize,
        durationMs: Int64
    ) -> Bool {
        let ordered = segments
            .filter { segment in
                segment.startMs >= 0 &&
                    segment.endMs > segment.startMs &&
                    segment.endMs <= durationMs &&
                    !segment.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            }
            .sorted { ($0.startMs, $0.id.uuidString) < ($1.startMs, $1.id.uuidString) }
        var cues: [CaptionCue] = []
        for segment in ordered {
            let trimmed = segment.text.trimmingCharacters(in: .whitespacesAndNewlines)
            if !cues.isEmpty, segment.startMs < cues[cues.count - 1].endMs {
                cues[cues.count - 1].endMs = max(cues[cues.count - 1].endMs, segment.endMs)
                if cues[cues.count - 1].text != trimmed {
                    cues[cues.count - 1].text += "\n" + trimmed
                }
            } else {
                cues.append(CaptionCue(
                    startMs: segment.startMs,
                    endMs: segment.endMs,
                    text: trimmed
                ))
            }
        }
        guard !cues.isEmpty else { return false }

        let horizontalInset = renderSize.width * 0.08
        let containerHeight = max(renderSize.height * 0.14, 64)
        let containerFrame = CGRect(
            x: horizontalInset,
            y: renderSize.height * 0.78,
            width: max(renderSize.width - horizontalInset * 2, 1),
            height: min(containerHeight, renderSize.height * 0.2)
        )
        let fontSize = min(max(renderSize.height * 0.036, 18), 58)
        let font = NSFont.systemFont(ofSize: fontSize, weight: .semibold)

        for cue in cues {
            let container = CALayer()
            container.frame = containerFrame
            container.backgroundColor = NSColor.black.withAlphaComponent(0.72).cgColor
            container.cornerRadius = max(renderSize.height * 0.012, 8)
            container.opacity = 0

            let text = CATextLayer()
            text.string = cue.text.count <= 2_000
                ? cue.text
                : String(cue.text.prefix(1_999)) + "…"
            text.frame = container.bounds.insetBy(
                dx: max(renderSize.width * 0.018, 12),
                dy: max(renderSize.height * 0.012, 8)
            )
            text.font = font
            text.fontSize = fontSize
            text.foregroundColor = NSColor.white.cgColor
            text.alignmentMode = .center
            text.truncationMode = .end
            text.isWrapped = true
            text.contentsScale = 2
            container.addSublayer(text)

            let segmentDuration = Double(cue.endMs - cue.startMs) / 1_000
            let fadeFraction = min(0.25, 0.08 / max(segmentDuration, 0.001))
            let opacity = CAKeyframeAnimation(keyPath: "opacity")
            opacity.keyTimes = [
                0,
                NSNumber(value: fadeFraction),
                NSNumber(value: 1 - fadeFraction),
                1
            ]
            opacity.values = [0, 1, 1, 0]
            opacity.duration = segmentDuration
            opacity.beginTime = AVCoreAnimationBeginTimeAtZero
                + Double(cue.startMs) / 1_000
            opacity.calculationMode = .linear
            opacity.isRemovedOnCompletion = false
            opacity.fillMode = .both
            container.add(opacity, forKey: "displaypilot-caption-opacity")
            parent.addSublayer(container)
        }
        return true
    }

    static func deduplicatedCursorEvents(
        _ events: [CursorEvent],
        durationMs: Int64
    ) -> [CursorEvent] {
        var byTime: [Int64: CursorEvent] = [:]
        for event in events where event.timeMs >= 0 && event.timeMs <= durationMs {
            byTime[event.timeMs] = event
        }
        var ordered = byTime.values.sorted {
            ($0.timeMs, $0.id.uuidString) < ($1.timeMs, $1.id.uuidString)
        }
        guard let first = ordered.first else { return [] }
        if first.timeMs > 0 {
            var initial = first
            initial.timeMs = 0
            ordered.insert(initial, at: 0)
        }
        if let last = ordered.last, last.timeMs < durationMs {
            var terminal = last
            terminal.timeMs = durationMs
            ordered.append(terminal)
        }
        return ordered
    }

}
