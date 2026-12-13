import AppKit
import Foundation
import ImageIO

extension ExtensionClipboardIngestionService {
    func makeItem(
        _ artifact: DisplayPilotExtensionArtifact,
        settings: ClipboardSettings
    ) throws -> ClipboardItem {
        let date = Date()
        let source = ClipboardSource(
            bundleIdentifier: "de.vossmedien.DisplayPilot.extension.\(extensionID.rawValue)",
            applicationName: extensionName,
            deviceIdentifier: localDevice.identifier,
            deviceName: localDevice.name,
            displayIdentifier: artifact.sourceDisplayID,
            workspaceIdentifier: nil,
            projectIdentifier: nil,
            confidence: .exact
        )

        switch artifact {
        case .text(let text):
            let classifications = RuleBasedClipboardClassifier()
                .classifications(forText: text.text)
                .union(text.classifications)
            return ClipboardItem(
                kind: .text,
                representations: [plainTextRepresentation(text.text)],
                source: source,
                occurredAt: date,
                observedAt: date,
                sequence: 0,
                title: text.title ?? title(for: text.text),
                classifications: classifications
            )
        case .barcode(let barcode):
            let isLink = URL(string: barcode.payload)?.scheme != nil
            return ClipboardItem(
                kind: isLink ? .link : .text,
                representations: [plainTextRepresentation(barcode.payload)],
                source: source,
                occurredAt: date,
                observedAt: date,
                sequence: 0,
                title: title(for: barcode.payload),
                classifications: isLink ? [.link, .reference] : [.text, .reference]
            )
        case .color(let color):
            let payload = ClipboardColorPayload(
                red: color.red,
                green: color.green,
                blue: color.blue,
                alpha: color.alpha,
                sourceColorSpaceName: color.colorSpaceName,
                originalFormattedValue: color.formattedValue
            )
            return ClipboardItem(
                kind: .color,
                representations: [
                    try payload.encodedRepresentation(representationIndex: 0),
                    ClipboardRepresentation(
                        representationIndex: 1,
                        typeIdentifier: NSPasteboard.PasteboardType.string.rawValue,
                        kind: .plainText,
                        data: Data(color.formattedValue.utf8)
                    )
                ],
                source: source,
                occurredAt: date,
                observedAt: date,
                sequence: 0,
                title: color.formattedValue,
                classifications: [.color]
            )
        case .image(let image):
            try validate(image, settings: settings)
            return ClipboardItem(
                kind: .image,
                representations: [
                    ClipboardRepresentation(
                        representationIndex: 0,
                        typeIdentifier: NSPasteboard.PasteboardType.png.rawValue,
                        kind: .image,
                        data: image.pngData
                    ),
                    try ClipboardImageMetadata(
                        pixelWidth: image.pixelWidth,
                        pixelHeight: image.pixelHeight
                    ).encodedRepresentation(representationIndex: 1)
                ],
                source: source,
                occurredAt: date,
                observedAt: date,
                sequence: 0,
                title: image.title,
                classifications: [.image]
            )
        }
    }

    private func validate(_ image: ExtensionImageArtifact, settings: ClipboardSettings) throws {
        guard !image.pngData.isEmpty else { throw DisplayPilotExtensionError.invalidPayload }
        let byteLimit = min(settings.maximumImageBytes, ExtensionImageArtifact.maximumPNGBytes)
        guard image.pngData.count <= byteLimit else {
            throw DisplayPilotExtensionError.storageLimitExceeded
        }
        guard image.pixelWidth > 0,
              image.pixelHeight > 0,
              image.pixelWidth <= ExtensionImageArtifact.maximumDimension,
              image.pixelHeight <= ExtensionImageArtifact.maximumDimension else {
            throw DisplayPilotExtensionError.invalidPayload
        }
        let (pixelCount, overflow) = image.pixelWidth.multipliedReportingOverflow(by: image.pixelHeight)
        guard !overflow, pixelCount <= ExtensionImageArtifact.maximumPixelCount else {
            throw DisplayPilotExtensionError.storageLimitExceeded
        }
        guard image.pngData.starts(with: [137, 80, 78, 71, 13, 10, 26, 10]),
              let source = CGImageSourceCreateWithData(image.pngData as CFData, nil),
              CGImageSourceGetCount(source) == 1,
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              (properties[kCGImagePropertyPixelWidth] as? NSNumber)?.intValue == image.pixelWidth,
              (properties[kCGImagePropertyPixelHeight] as? NSNumber)?.intValue == image.pixelHeight else {
            throw DisplayPilotExtensionError.invalidPayload
        }
    }

    private func plainTextRepresentation(_ text: String) -> ClipboardRepresentation {
        ClipboardRepresentation(
            typeIdentifier: NSPasteboard.PasteboardType.string.rawValue,
            kind: .plainText,
            data: Data(text.utf8)
        )
    }

    func title(for text: String) -> String? {
        let firstLine = text.split(whereSeparator: \.isNewline).first.map(String.init) ?? text
        let collapsed = firstLine.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        return collapsed.isEmpty ? nil : String(collapsed.prefix(160))
    }
}
