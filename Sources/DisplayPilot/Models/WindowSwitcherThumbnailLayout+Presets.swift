extension WindowSwitcherThumbnailLayout {
    static let dense = WindowSwitcherThumbnailLayout(
        overlayWidth: 1_972,
        columnCount: 6,
        minColumnWidth: 155,
        maxColumnWidth: 315,
        gridSpacing: 8,
        previewHeight: 168,
        fallbackIconSize: 38,
        itemPadding: 7,
        titleFontSize: 13.5,
        subtitleFontSize: 11,
        titleBlockHeight: 36,
        itemCornerRadius: 8,
        previewCornerRadius: 7
    )

    static let compact = WindowSwitcherThumbnailLayout(
        overlayWidth: 1_828,
        columnCount: 5,
        minColumnWidth: 170,
        maxColumnWidth: 350,
        gridSpacing: 9,
        previewHeight: 185,
        fallbackIconSize: 40,
        itemPadding: 8,
        titleFontSize: 14,
        subtitleFontSize: 11.5,
        titleBlockHeight: 38,
        itemCornerRadius: 8,
        previewCornerRadius: 7
    )

    static let regular = WindowSwitcherThumbnailLayout(
        overlayWidth: 1_712,
        columnCount: 4,
        minColumnWidth: 190,
        maxColumnWidth: 410,
        gridSpacing: 10,
        previewHeight: 210,
        fallbackIconSize: 44,
        itemPadding: 9,
        titleFontSize: 14.5,
        subtitleFontSize: 12,
        titleBlockHeight: 40,
        itemCornerRadius: 9,
        previewCornerRadius: 8
    )

    static let large = WindowSwitcherThumbnailLayout(
        overlayWidth: 1_094,
        columnCount: 2,
        minColumnWidth: 260,
        maxColumnWidth: 520,
        gridSpacing: 12,
        previewHeight: 260,
        fallbackIconSize: 52,
        itemPadding: 10,
        titleFontSize: 16,
        subtitleFontSize: 12.5,
        titleBlockHeight: 44,
        itemCornerRadius: 10,
        previewCornerRadius: 9
    )
}
