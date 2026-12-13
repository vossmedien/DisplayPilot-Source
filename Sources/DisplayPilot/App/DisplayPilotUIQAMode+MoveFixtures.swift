import Foundation
import UniformTypeIdentifiers

/// Lab-only fixtures for the lossless protected-move checks. Compiled into the
/// app but reachable only through the internal UI-QA runtime.
extension DisplayPilotUIQAMode {
    /// Lab-only fixtures for the lossless-move checks: one entry above the
    /// protected-text limit and one mixed entry with text plus an image.
    static func oversizedFixtureItem() -> ClipboardItem {
        let date = Date(timeIntervalSince1970: 1_787_200_000)
        return ClipboardItem(
            id: "uiqa-move-oversized",
            kind: .text,
            representations: [ClipboardRepresentation(
                typeIdentifier: "public.utf8-plain-text",
                kind: .plainText,
                data: Data(String(
                    repeating: "Sehr langer QA-Text ",
                    count: 12_000
                ).utf8)
            )],
            source: fixtureSource(),
            occurredAt: date,
            observedAt: date,
            sequence: 0,
            title: "QA-Überlanger Text",
            classifications: [.text]
        )
    }

    static func mixedFixtureItem() throws -> ClipboardItem {
        let date = Date(timeIntervalSince1970: 1_787_199_000)
        return ClipboardItem(
            id: "uiqa-move-mixed",
            kind: .mixed,
            representations: [
                ClipboardRepresentation(
                    typeIdentifier: "public.utf8-plain-text",
                    kind: .plainText,
                    data: Data("https://example.invalid/qa/mixed".utf8)
                ),
                ClipboardRepresentation(
                    representationIndex: 1,
                    typeIdentifier: UTType.png.identifier,
                    kind: .image,
                    data: try fixturePNG(index: 77)
                )
            ],
            source: fixtureSource(),
            occurredAt: date,
            observedAt: date,
            sequence: 0,
            title: "QA-Gemischt mit Bild",
            classifications: [.image, .link]
        )
    }

    private static func fixtureSource() -> ClipboardSource {
        ClipboardSource(
            bundleIdentifier: "de.vossmedien.DisplayPilot.uiqa",
            applicationName: "QA Labor",
            deviceIdentifier: "uiqa-device",
            deviceName: "QA Mac",
            workspaceIdentifier: nil,
            projectIdentifier: nil,
            confidence: .exact
        )
    }
}
