import AppKit
import CryptoKit
import Foundation
import UniformTypeIdentifiers

@MainActor
extension DisplayPilotUIQAMode {
    static func fixtureSnippet() -> ClipboardSnippet {
        ClipboardSnippet(
            id: "uiqa-snippet-local",
            name: "QA-Snippet lokal",
            template: "DisplayPilot bereitet dieses Snippet ausschließlich lokal vor.",
            collectionIDs: ["uiqa-work"],
            isExpansionEnabled: false,
            createdAt: Date(timeIntervalSince1970: 1_787_300_000),
            updatedAt: Date(timeIntervalSince1970: 1_787_300_000)
        )
    }

    static func fixtureCollections() -> [ClipboardCollection] {
        [
            ClipboardCollection(
                id: "uiqa-work",
                name: "Arbeit",
                colorHex: "#36B37E",
                iconKind: .emoji,
                iconValue: "🛠"
            ),
            ClipboardCollection(
                id: "uiqa-prompts",
                name: "Prompts",
                colorHex: "#FF5A67",
                iconKind: .emoji,
                iconValue: "✨"
            ),
            ClipboardCollection(
                id: "uiqa-colors",
                name: "Farben",
                colorHex: "#2684FF",
                iconKind: .sfSymbol,
                iconValue: "paintpalette.fill"
            )
        ]
    }

    static func fixtureItem(index: Int) throws -> ClipboardItem {
        let date = Date(timeIntervalSince1970: 1_787_300_000 - Double(index * 41))
        let sourceApplication = fixtureSourceApplication(index: index)
        let source = ClipboardSource(
            bundleIdentifier: sourceApplication.bundleIdentifier,
            applicationName: sourceApplication.name,
            deviceIdentifier: "uiqa-device",
            deviceName: "QA Mac",
            workspaceIdentifier: nil,
            projectIdentifier: nil,
            confidence: .exact
        )
        var collectionIDs: Set<String> = []
        if index.isMultiple(of: 2) { collectionIDs.insert("uiqa-work") }
        if index.isMultiple(of: 5) { collectionIDs.insert("uiqa-prompts") }

        let kind: ClipboardItemKind
        let representations: [ClipboardRepresentation]
        let title: String
        let classifications: Set<ClipboardClassification>
        switch index % 10 {
        case 0:
            if index == 0 {
                let videoURL = URL(fileURLWithPath: "/System/Library/CoreServices/ControlCenter.app/Contents/Resources/BentoGalleryIntroduction.mov")
                kind = .files
                title = "BentoGalleryIntroduction.mov"
                representations = [
                    ClipboardRepresentation(
                        typeIdentifier: UTType.fileURL.identifier,
                        kind: .fileURLs,
                        data: Data(videoURL.absoluteString.utf8)
                    )
                ]
                classifications = [.file]
            } else {
                kind = .image
                title = "Screenshot-Ausschnitt \(index + 1)"
                representations = [
                    ClipboardRepresentation(
                        typeIdentifier: UTType.png.identifier,
                        kind: .image,
                        data: try fixturePNG(index: index)
                    )
                ]
                classifications = [.image]
            }
        case 1:
            kind = .color
            let color = fixtureColor(index: index)
            title = color.originalFormattedValue
            representations = [
                ClipboardRepresentation(
                    typeIdentifier: UTType.utf8PlainText.identifier,
                    kind: .plainText,
                    data: Data(color.originalFormattedValue.utf8)
                ),
                try color.encodedRepresentation(representationIndex: 1)
            ]
            collectionIDs.insert("uiqa-colors")
            classifications = [.color]
        case 2:
            kind = .link
            let value = index == 2
                ? "https://www.apple.com/macos/"
                : "https://example.invalid/displaypilot/qa/\(index + 1)"
            title = index == 2 ? "macOS – Apple" : "DisplayPilot QA-Link \(index + 1)"
            representations = [
                ClipboardRepresentation(
                    typeIdentifier: UTType.url.identifier,
                    kind: .url,
                    data: Data(value.utf8)
                )
            ]
            classifications = [.link]
        default:
            kind = .text
            let value = "QA-Notiz \(index + 1) — Grüße 👋\nDrag & Drop, Kontextmenü und flüssiges Scrollen werden sichtbar geprüft."
            title = "QA-Notiz \(index + 1)"
            representations = [
                ClipboardRepresentation(
                    typeIdentifier: UTType.utf8PlainText.identifier,
                    kind: .plainText,
                    data: Data(value.utf8)
                )
            ]
            classifications = [.text]
        }

        return ClipboardItem(
            id: String(format: "uiqa-item-%03d", index),
            kind: kind,
            representations: representations,
            source: source,
            occurredAt: date,
            observedAt: date,
            sequence: Int64(index + 1),
            copyCount: index % 7 + 1,
            title: title,
            classifications: classifications,
            collectionIDs: collectionIDs,
            isPinned: index.isMultiple(of: 11)
        )
    }

    static func fixtureSourceApplication(index: Int) -> (bundleIdentifier: String, name: String) {
        switch index % 4 {
        case 0: ("com.apple.Preview", "Vorschau")
        case 1: ("com.apple.Safari", "Safari")
        case 2: ("com.apple.finder", "Finder")
        default: ("com.apple.Notes", "Notizen")
        }
    }

    static func fixtureColor(index: Int) -> ClipboardColorPayload {
        let formats = [
            "#2666B8",
            "rgb(38 102 184 / 0.42)",
            "hsl(213 66% 44% / 0.72)",
            "lch(44% 48 272 / 0.64)",
            "oklch(55% 0.14 255 / 0.58)",
            "cmyk(79% 45% 0% 28% / 0.81)",
            "color(display-p3 0.18 0.39 0.72 / 0.66)"
        ]
        let original = formats[(index / 10) % formats.count]
        return ClipboardColorPayload(
            red: 0.15 + Double(index % 3) * 0.12,
            green: 0.34 + Double(index % 4) * 0.08,
            blue: 0.72,
            alpha: index.isMultiple(of: 3) ? 0.42 : 1,
            sourceColorSpaceName: original.hasPrefix("color(display-p3") ? "Display P3" : "sRGB",
            originalFormattedValue: original
        )
    }

    static func fixturePNG(index: Int) throws -> Data {
        guard let bitmap = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: 320,
            pixelsHigh: 180,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bitmapFormat: [],
            bytesPerRow: 0,
            bitsPerPixel: 0
        ), let context = NSGraphicsContext(bitmapImageRep: bitmap)
        else { throw DisplayPilotUIQAError.imageEncodingFailed }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = context
        let hue = CGFloat(index % 10) / 10
        NSColor(calibratedHue: hue, saturation: 0.72, brightness: 0.84, alpha: 1).setFill()
        NSRect(x: 0, y: 0, width: 320, height: 180).fill()
        NSColor.white.withAlphaComponent(0.72).setFill()
        NSBezierPath(roundedRect: NSRect(x: 24, y: 24, width: 272, height: 132), xRadius: 20, yRadius: 20).fill()
        NSColor(calibratedHue: 1 - hue, saturation: 0.62, brightness: 0.72, alpha: 0.9).setFill()
        NSBezierPath(ovalIn: NSRect(x: 112, y: 42, width: 96, height: 96)).fill()
        context.flushGraphics()
        NSGraphicsContext.restoreGraphicsState()
        guard let data = bitmap.representation(using: .png, properties: [:]) else {
            throw DisplayPilotUIQAError.imageEncodingFailed
        }
        return data
    }
}
