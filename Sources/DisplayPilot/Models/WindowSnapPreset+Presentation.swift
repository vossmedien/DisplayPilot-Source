import Foundation

extension WindowSnapPreset {
    var previewFrame: CodableRect {
        let width = min(max(normalizedFrame.width, 0.12), 1)
        let height = min(max(normalizedFrame.height, 0.12), 1)
        return CodableRect(
            x: min(max(normalizedFrame.x, 0), 1 - width),
            y: min(max(normalizedFrame.y, 0), 1 - height),
            width: width,
            height: height
        )
    }

    var placementSummary: String {
        let frame = previewFrame
        if frame.width >= 0.9, frame.height >= 0.9 {
            return L10n.string("windows.customSnap.placement.full", "Fast vollflächig")
        }

        if frame.height >= 0.9 {
            return L10n.format(
                "windows.customSnap.placement.fullHeight",
                "%@ · volle Höhe",
                horizontalPlacementTitle(frame)
            )
        }

        if frame.width >= 0.9 {
            return L10n.format(
                "windows.customSnap.placement.fullWidth",
                "%@ · volle Breite",
                verticalPlacementTitle(frame)
            )
        }

        return L10n.format(
            "windows.customSnap.placement.grid",
            "%@ · %@",
            verticalPlacementTitle(frame),
            horizontalPlacementTitle(frame)
        )
    }

    var sizeSummary: String {
        let frame = previewFrame
        return L10n.format(
            "windows.customSnap.sizeSummary",
            "%d %% breit · %d %% hoch",
            Int((frame.width * 100).rounded()),
            Int((frame.height * 100).rounded())
        )
    }

    var accessibilitySummary: String {
        "\(displayName), \(placementSummary), \(sizeSummary)"
    }

    private func horizontalPlacementTitle(_ frame: CodableRect) -> String {
        let centerX = frame.x + frame.width / 2
        if centerX < 0.34 {
            return L10n.string("windows.customSnap.horizontal.left", "links")
        }
        if centerX > 0.66 {
            return L10n.string("windows.customSnap.horizontal.right", "rechts")
        }
        return L10n.string("windows.customSnap.horizontal.center", "mittig")
    }

    private func verticalPlacementTitle(_ frame: CodableRect) -> String {
        let centerY = frame.y + frame.height / 2
        if centerY < 0.34 {
            return L10n.string("windows.customSnap.vertical.bottom", "unten")
        }
        if centerY > 0.66 {
            return L10n.string("windows.customSnap.vertical.top", "oben")
        }
        return L10n.string("windows.customSnap.vertical.middle", "zentral")
    }
}
