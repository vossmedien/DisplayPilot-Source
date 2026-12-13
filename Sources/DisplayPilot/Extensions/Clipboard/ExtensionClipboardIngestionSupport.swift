import Foundation

struct ExtensionRuntimeGatedPasteboardWriter: ClipboardPasteboardWriting {
    let extensionID: DisplayPilotExtensionID
    let writer: any ClipboardPasteboardWriting
    let featureRuntimeAccessProvider: ClipboardFeatureRuntimeAccessProvider

    func write(_ item: ClipboardItem, asPlainText: Bool) async throws {
        try await requireExtensionAccess()
        try await writer.write(item, asPlainText: asPlainText)
        try await requireExtensionAccess()
    }

    private func requireExtensionAccess() async throws {
        try Task.checkCancellation()
        let allowed = await featureRuntimeAccessProvider(.extensionFeature(extensionID))
        try Task.checkCancellation()
        guard allowed else { throw DisplayPilotExtensionError.unavailable(extensionID) }
    }
}

enum ExtensionClipboardIngestionError: LocalizedError {
    case sensitiveSnippet

    var errorDescription: String? {
        L10n.string(
            "extension.clipboard.error.sensitiveSnippet",
            "Der erkannte Inhalt sieht wie ein Passwort oder Schlüssel aus und wurde nicht dauerhaft gespeichert."
        )
    }
}

extension DisplayPilotExtensionArtifact {
    var sourceDisplayID: String? {
        switch self {
        case .text(let artifact): artifact.sourceDisplayID
        case .color(let artifact): artifact.sourceDisplayID
        case .image(let artifact): artifact.sourceDisplayID
        case .barcode(let artifact): artifact.sourceDisplayID
        }
    }

    var prefersPlainText: Bool {
        switch self {
        case .text, .barcode: true
        case .color, .image: false
        }
    }
}
