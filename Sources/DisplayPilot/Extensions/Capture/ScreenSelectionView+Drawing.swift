import AppKit

extension ScreenSelectionView {
    func drawRegionOverlay() {
        NSColor.black.withAlphaComponent(0.24).setFill()
        if let selectionRect {
            let path = NSBezierPath(rect: bounds)
            path.appendRect(selectionRect)
            path.windingRule = .evenOdd
            path.fill()
            NSColor.controlAccentColor.withAlphaComponent(0.95).setStroke()
            let border = NSBezierPath(roundedRect: selectionRect.insetBy(dx: 1, dy: 1), xRadius: 3, yRadius: 3)
            border.lineWidth = 2
            border.stroke()
            drawDimensions(for: selectionRect)
        } else {
            bounds.fill()
        }
        if !windowCandidates.isEmpty { drawWindowSelectionHint() }
    }

    private func drawWindowSelectionHint() {
        let textAttributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 13, weight: .medium),
            .foregroundColor: NSColor.white
        ]
        let keyAttributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 12, weight: .semibold),
            .foregroundColor: NSColor.black.withAlphaComponent(0.85)
        ]
        let keyHeight: CGFloat = 20
        let segments = ScreenSelectionKeyHint.segments()
        let widths = segments.map { segment in
            switch segment {
            case .text(let text): ceil(text.size(withAttributes: textAttributes).width)
            case .key(let key): max(ceil(key.size(withAttributes: keyAttributes).width) + 12, keyHeight)
            }
        }
        let contentWidth = widths.reduce(0, +)
        let rect = backingAlignedRect(CGRect(x: bounds.midX - contentWidth / 2 - 12, y: bounds.minY + 24,
                                             width: contentWidth + 24, height: keyHeight + 14),
                                      options: .alignAllEdgesNearest)
        NSColor.black.withAlphaComponent(0.75).setFill()
        NSBezierPath(roundedRect: rect, xRadius: 9, yRadius: 9).fill()
        var x = rect.minX + 12
        for (segment, width) in zip(segments, widths) {
            switch segment {
            case .text(let text):
                let height = text.size(withAttributes: textAttributes).height
                text.draw(at: CGPoint(x: x, y: rect.midY - height / 2), withAttributes: textAttributes)
            case .key(let key):
                let keyRect = CGRect(x: x, y: rect.midY - keyHeight / 2, width: width, height: keyHeight)
                drawKeycap(key, in: backingAlignedRect(keyRect, options: .alignAllEdgesNearest), attributes: keyAttributes)
            }
            x += width
        }
    }

    /// Light keycap with a darker bottom lip, like macOS shortcut hints; the dark
    /// hint plate keeps it legible over light and dark captures alike.
    private func drawKeycap(_ key: String, in rect: CGRect, attributes: [NSAttributedString.Key: Any]) {
        let lip: CGFloat = 1.5
        NSColor(white: 0.6, alpha: 1).setFill()
        NSBezierPath(roundedRect: rect, xRadius: 5, yRadius: 5).fill()
        let face = CGRect(x: rect.minX, y: rect.minY + lip, width: rect.width, height: rect.height - lip)
        NSColor(white: 0.96, alpha: 1).setFill()
        NSBezierPath(roundedRect: face, xRadius: 5, yRadius: 5).fill()
        let size = key.size(withAttributes: attributes)
        key.draw(at: CGPoint(x: face.midX - size.width / 2, y: face.midY - size.height / 2), withAttributes: attributes)
    }

    private func drawDimensions(for rect: CGRect) {
        guard rect.width >= 40, rect.height >= 22 else { return }
        let text = "\(Int(rect.width.rounded())) × \(Int(rect.height.rounded()))"
        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .medium),
            .foregroundColor: NSColor.white
        ]
        let size = text.size(withAttributes: attributes)
        let background = CGRect(
            x: rect.midX - size.width / 2 - 7,
            y: max(rect.minY + 6, rect.midY - size.height / 2 - 4),
            width: size.width + 14,
            height: size.height + 8
        )
        NSColor.black.withAlphaComponent(0.62).setFill()
        NSBezierPath(roundedRect: background, xRadius: 5, yRadius: 5).fill()
        text.draw(at: CGPoint(x: background.minX + 7, y: background.minY + 4), withAttributes: attributes)
    }
}

/// The window hint keeps its sentence localized and draws the keys as keycaps
/// at the template's `%1$@` (⌘) and `%2$@` (esc) positions.
enum ScreenSelectionKeyHint {
    enum Segment: Equatable {
        case text(String)
        case key(String)
    }

    static let keys = ["⌘", "esc"]

    static func segments() -> [Segment] {
        segments(
            template: L10n.string(
                "screenshot.selection.windowHint.keycaps",
                "%1$@ halten und klicken: ganzes Fenster · %2$@ abbrechen"
            ),
            keys: keys
        )
    }

    /// Spoken form for VoiceOver, which cannot read the drawn keycaps.
    static var accessibilityText: String {
        L10n.string(
            "screenshot.selection.windowHint",
            "Befehlstaste halten und klicken: ganzes Fenster · Escape: abbrechen"
        )
    }

    static func segments(template: String, keys: [String]) -> [Segment] {
        var result: [Segment] = []
        var rest = Substring(template)
        while let range = rest.range(of: #"%[1-9]\$@"#, options: .regularExpression) {
            if range.lowerBound > rest.startIndex { result.append(.text(String(rest[..<range.lowerBound]))) }
            let index = Int(String(rest[range].dropFirst().prefix(1)))! - 1
            result.append(keys.indices.contains(index) ? .key(keys[index]) : .text(String(rest[range])))
            rest = rest[range.upperBound...]
        }
        if !rest.isEmpty { result.append(.text(String(rest))) }
        return result
    }
}
