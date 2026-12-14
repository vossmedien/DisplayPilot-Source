import AppKit

enum WindowDragSnapOverlayLayout {
    static let radialWidth: CGFloat = 400
    static let radialBaseHeight: CGFloat = 530
    static let radialCenter: CGFloat = 200

    static func radialHeight(transferCount: Int) -> CGFloat {
        radialBaseHeight + CGFloat((transferCount + 2) / 3) * 60
    }

    static func radialFrame(anchor: CGPoint, visibleFrame: CGRect, transferCount: Int) -> CGRect {
        let height = radialHeight(transferCount: transferCount)
        let scale = min(1, max(1, visibleFrame.width - 24) / radialWidth,
                        max(1, visibleFrame.height - 24) / height)
        let size = CGSize(width: radialWidth * scale, height: height * scale)
        let origin = CGPoint(x: anchor.x - radialCenter * scale,
                             y: anchor.y - size.height + radialCenter * scale)
        return CGRect(origin: CGPoint(
            x: min(max(origin.x, visibleFrame.minX + 12), visibleFrame.maxX - size.width - 12),
            y: min(max(origin.y, visibleFrame.minY + 12), visibleFrame.maxY - size.height - 12)
        ), size: size)
    }

    static func radialTargetContains(_ point: CGPoint, frame: CGRect) -> Bool {
        guard frame.width > 0, frame.height > 0 else { return false }
        // Round actions and transfer chips share the view's Capsule hit shape.
        let radius = min(frame.width, frame.height) / 2
        return CGPath(roundedRect: frame, cornerWidth: radius, cornerHeight: radius, transform: nil)
            .contains(point)
    }

    static let mergeIndicatorHeight: CGFloat = 36
    static let mergeIndicatorMargin: CGFloat = 6
    static let mergeIndicatorMinimumWidth: CGFloat = 132
    static let mergeIndicatorMaximumWidth: CGFloat = 320

    @MainActor
    static func mergeIndicatorFrame(
        destinationFrame: CGRect,
        applicationName: String,
        isReady: Bool
    ) -> CGRect {
        let title = mergeTitle(applicationName: applicationName, isReady: isReady)
        let font = NSFont.systemFont(ofSize: NSFont.smallSystemFontSize, weight: .semibold)
        let textWidth = ceil((title as NSString).size(withAttributes: [.font: font]).width)
        let availableWidth = max(1, destinationFrame.width - mergeIndicatorMargin * 4)
        let width = min(
            availableWidth,
            min(
                mergeIndicatorMaximumWidth,
                max(mergeIndicatorMinimumWidth, textWidth + 52)
            )
        )
        let x = min(
            max(destinationFrame.midX - width / 2, destinationFrame.minX + mergeIndicatorMargin),
            destinationFrame.maxX - mergeIndicatorMargin - width
        )
        let y = max(
            destinationFrame.minY + mergeIndicatorMargin,
            destinationFrame.maxY - mergeIndicatorHeight - mergeIndicatorMargin
        )
        return WindowRecoveryService.pixelAlignedFrame(CGRect(
            x: x,
            y: y,
            width: width,
            height: mergeIndicatorHeight
        ))
    }

    static func mergeTitle(applicationName: String, isReady: Bool) -> String {
        isReady
            ? L10n.format(
                "windows.tabGroups.drag.ready",
                "Loslassen: mit %@ stapeln",
                applicationName
            )
            : L10n.format(
                "windows.tabGroups.drag.hover",
                "Kurz halten, um mit %@ zu stapeln",
                applicationName
            )
    }
}

