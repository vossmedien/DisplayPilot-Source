import AppKit
import Foundation

enum ClipboardCopyCenterError: Error, Equatable {
    case notConfigured
}

/// Single application-level entry point for explicit copy buttons.
///
/// User-generated values are persisted through the configured paste service before
/// publication. Secrets, recovery material, and temporary values use the internal
/// intent and receive both the DisplayPilot self-write marker and macOS' concealed
/// pasteboard marker without entering normal clipboard history.
@MainActor
final class ClipboardCopyCenter {
    static let shared = ClipboardCopyCenter()

    private var pasteService: (any ClipboardPasting)?
    private var localDevice = LocalDeviceIdentity(identifier: "local", name: "Mac")
    private let imageEncoder = ScreenshotPNGEncoder()
    private let internalWriteCoordinator: ClipboardWriteCoordinator

    init(
        internalWriter: any ClipboardPasteboardWriting = NativeClipboardPasteboardWriter()
    ) {
        internalWriteCoordinator = ClipboardWriteCoordinator(pasteboardWriter: internalWriter)
    }

    func configure(
        pasteService: any ClipboardPasting,
        localDevice: LocalDeviceIdentity
    ) {
        self.pasteService = pasteService
        self.localDevice = localDevice
    }

    func copyGeneratedText(_ text: String, title: String? = nil) async throws {
        guard let pasteService else { throw ClipboardCopyCenterError.notConfigured }
        let item = makeTextItem(text, title: title, includesConcealedMarker: false)
        try await pasteService.copyGenerated(item, asPlainText: true)
    }

    func copyGeneratedImage(_ image: CGImage, title: String, original: ImageOriginalArtifact? = nil) async throws {
        guard let pasteService else { throw ClipboardCopyCenterError.notConfigured }
        let data: Data
        let typeIdentifier: String
        if let original, original.image === image {
            data = original.data
            typeIdentifier = original.typeIdentifier
        } else {
            data = try await imageEncoder.encode(image)
            typeIdentifier = "public.png"
        }
        try Task.checkCancellation()
        let now = Date()
        let item = ClipboardItem(
            kind: .image,
            representations: [.init(
                representationIndex: 0, typeIdentifier: typeIdentifier, kind: .image, data: data
            )],
            source: source, occurredAt: now, observedAt: now, sequence: 0,
            title: title, classifications: [.image]
        )
        try await pasteService.copyGenerated(item, asPlainText: false)
    }

    func copyGeneratedColor(
        _ value: ColorValue,
        formattedValue: String,
        format: ColorTextFormat
    ) async throws {
        guard let pasteService else { throw ClipboardCopyCenterError.notConfigured }
        let clamped = value.clamped
        let payload = ClipboardColorPayload(
            red: clamped.red,
            green: clamped.green,
            blue: clamped.blue,
            alpha: clamped.alpha,
            sourceColorSpaceName: value.sourceColorSpace,
            originalFormattedValue: formattedValue,
            outputFormat: ClipboardColorOutputFormat(rawValue: format.rawValue)
        )
        let item = ClipboardItem(
            kind: .color,
            representations: [
                try payload.encodedRepresentation(representationIndex: 0),
                ClipboardRepresentation(
                    representationIndex: 1,
                    typeIdentifier: NSPasteboard.PasteboardType.string.rawValue,
                    kind: .plainText,
                    data: Data(formattedValue.utf8)
                )
            ],
            source: source,
            occurredAt: Date(),
            observedAt: Date(),
            sequence: 0,
            title: formattedValue,
            classifications: [.color]
        )
        try await pasteService.copyGenerated(item, asPlainText: false)
    }

    func copySensitiveText(_ text: String, title: String? = nil) async throws {
        let item = makeTextItem(text, title: title, includesConcealedMarker: true)
        _ = try await internalWriteCoordinator.perform(.internalPasteTransaction(
            ClipboardPasteboardWriteRequest(item: item, asPlainText: false)
        ))
    }

    func copyProtectedRecord(_ record: SensitiveClipboardVaultRecord) async throws {
        try Task.checkCancellation()
        guard let pasteService else { throw ClipboardCopyCenterError.notConfigured }
        var item = makeTextItem(record.text, title: record.title, includesConcealedMarker: true)
        item.id = ClipboardShelfEntryIdentifier.protected(record.id)
        // Replay keeps the existing vault identity. The configured recorder owns
        // recency updates and revalidates current runtime, session and pause gates.
        try await pasteService.copyOnly(item, asPlainText: false)
    }

    private var source: ClipboardSource {
        ClipboardSource(
            bundleIdentifier: Bundle.main.bundleIdentifier,
            applicationName: "DisplayPilot",
            deviceIdentifier: localDevice.identifier,
            deviceName: localDevice.name,
            workspaceIdentifier: nil,
            projectIdentifier: nil,
            confidence: .exact
        )
    }

    private func makeTextItem(
        _ text: String,
        title: String?,
        includesConcealedMarker: Bool
    ) -> ClipboardItem {
        let now = Date()
        var representations = [ClipboardRepresentation(
            representationIndex: 0,
            typeIdentifier: NSPasteboard.PasteboardType.string.rawValue,
            kind: .plainText,
            data: Data(text.utf8)
        )]
        if includesConcealedMarker {
            representations.append(ClipboardRepresentation(
                representationIndex: 1,
                typeIdentifier: ClipboardPasteboardTypes.concealed,
                kind: .custom,
                data: Data("1".utf8)
            ))
            representations.append(ClipboardRepresentation(
                representationIndex: 2,
                typeIdentifier: ClipboardPasteboardTypes.transient,
                kind: .custom,
                data: Data("1".utf8)
            ))
        }
        return ClipboardItem(
            kind: .text,
            representations: representations,
            source: source,
            occurredAt: now,
            observedAt: now,
            sequence: 0,
            title: title ?? String(text.prefix(160)),
            classifications: [.text]
        )
    }
}
