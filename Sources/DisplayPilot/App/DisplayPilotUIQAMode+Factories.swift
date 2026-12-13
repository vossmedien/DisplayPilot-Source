import AppKit
import CryptoKit
import Foundation
import UniformTypeIdentifiers

@MainActor
extension DisplayPilotUIQAMode {
    func makeSystemHealthProvider() -> (any SystemHealthProviding)? {
        guard systemHealthScenario == .batteryCrossing else { return nil }
        return DisplayPilotUIQASystemHealthProvider()
    }

    func makeRepositoryProvider() -> ClipboardRepositoryProvider {
        let locations = ClipboardStorageLocations.temporary(
            root: rootDirectory.appendingPathComponent("Clipboard", isDirectory: true)
        )
        let key = Data(SHA256.hash(data: Data("DisplayPilot.UIQA.\(identifier)".utf8)))
        return ClipboardRepositoryProvider(
            locationsFactory: { locations },
            repositoryFactory: { locations in
                SQLiteClipboardRepository(
                    locations: locations,
                    crypto: ClipboardCryptoService(
                        keyStore: VolatileClipboardKeyStore(values: [.localMaster: key])
                    )
                )
            }
        )
    }

    func makeClipboardHygienePasteboard() -> NSPasteboard {
        let pasteboard = NSPasteboard(
            name: NSPasteboard.Name("de.vossmedien.DisplayPilot.uiqa.\(identifier).clipboard-hygiene")
        )
        pasteboard.clearContents()
        pasteboard.setString(
            "https://example.com/article?utm_source=displaypilot&gclid=qa#details",
            forType: .string
        )
        return pasteboard
    }

    func makeRecorderProjectLibrary() -> RecorderProjectLibrary {
        RecorderProjectLibrary(
            rootDirectory: rootDirectory
                .appendingPathComponent("Recorder", isDirectory: true)
                .appendingPathComponent("Projects", isDirectory: true)
        )
    }

    func makeScreenshotEditorImage() throws -> CGImage {
        let width = 1_440
        let height = 900
        guard let bitmap = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: width,
            pixelsHigh: height,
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
        defer { NSGraphicsContext.restoreGraphicsState() }

        NSColor(calibratedWhite: 0.07, alpha: 1).setFill()
        NSRect(x: 0, y: 0, width: width, height: height).fill()

        let card = NSBezierPath(
            roundedRect: NSRect(x: 90, y: 90, width: 1_260, height: 720),
            xRadius: 34,
            yRadius: 34
        )
        NSColor(calibratedWhite: 0.96, alpha: 1).setFill()
        card.fill()

        let accent = NSBezierPath(
            roundedRect: NSRect(x: 140, y: 650, width: 1_160, height: 105),
            xRadius: 24,
            yRadius: 24
        )
        NSColor(calibratedRed: 0.92, green: 0.18, blue: 0.23, alpha: 1).setFill()
        accent.fill()

        let titleAttributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 42, weight: .bold),
            .foregroundColor: NSColor.white
        ]
        NSString(string: "DisplayPilot Screenshot QA").draw(
            at: NSPoint(x: 182, y: 678),
            withAttributes: titleAttributes
        )

        let headingAttributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 28, weight: .semibold),
            .foregroundColor: NSColor(calibratedWhite: 0.12, alpha: 1)
        ]
        let bodyAttributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedSystemFont(ofSize: 23, weight: .regular),
            .foregroundColor: NSColor(calibratedWhite: 0.2, alpha: 1)
        ]
        NSString(string: "Lokale Vorschau · Annotation · Schwärzung").draw(
            at: NSPoint(x: 160, y: 575),
            withAttributes: headingAttributes
        )

        let rows = [
            ("Konto", "QA-4711"),
            ("E-Mail", "qa@example.invalid"),
            ("Testwert", "DP_QA_REDACT_ME"),
            ("Hinweis", "Dieser Inhalt verlässt den Mac nicht.")
        ]
        for (index, row) in rows.enumerated() {
            let y = 475 - CGFloat(index * 78)
            NSColor(calibratedWhite: index.isMultiple(of: 2) ? 0.88 : 0.92, alpha: 1).setFill()
            NSBezierPath(
                roundedRect: NSRect(x: 160, y: y - 18, width: 1_120, height: 62),
                xRadius: 13,
                yRadius: 13
            ).fill()
            NSString(string: "\(row.0):  \(row.1)").draw(
                at: NSPoint(x: 190, y: y),
                withAttributes: bodyAttributes
            )
        }

        context.flushGraphics()
        guard let image = bitmap.cgImage else {
            throw DisplayPilotUIQAError.imageEncodingFailed
        }
        return image
    }

    func makeDeviceSyncKeyStore() -> any ClipboardKeyStoring {
        // The isolated UI-QA clients are re-signed under distinct identities so two
        // real processes can be driven independently. A root-scoped 0600 file keeps
        // their synthetic credentials restart-stable without Keychain ACL prompts or
        // any contact with the installed profile's production keys.
        DisplayPilotUIQAFileKeyStore(
            fileURL: rootDirectory.appendingPathComponent(
                ".device-sync-credentials.plist",
                isDirectory: false
            )
        )
    }

    func seedIfNeeded(repositoryProvider: ClipboardRepositoryProvider) async throws {
        try FileManager.default.createDirectory(
            at: rootDirectory,
            withIntermediateDirectories: true
        )
        try FileManager.default.setAttributes(
            [.posixPermissions: 0o700],
            ofItemAtPath: rootDirectory.path
        )
        let marker = rootDirectory.appendingPathComponent("\(Self.seedVersion).complete")
        if !FileManager.default.fileExists(atPath: marker.path) {
            let repository = try repositoryProvider.repository()
            try await repository.prepare()
            let collections = Self.fixtureCollections()
            for collection in collections {
                try await repository.saveCollection(collection)
            }
            try await repository.saveSnippet(Self.fixtureSnippet())
            for index in 0..<100 {
                _ = try await repository.upsert(try Self.fixtureItem(index: index))
            }
            if ProcessInfo.processInfo.arguments.contains("--ui-qa-move-limits") {
                _ = try await repository.upsert(Self.oversizedFixtureItem())
                _ = try await repository.upsert(Self.mixedFixtureItem())
            }
            try Data(Self.seedVersion.utf8).write(to: marker, options: .atomic)
        }
        try await seedSensitiveVaultIfNeeded()
        try await seedRecorderProjectIfNeeded()
    }

}
