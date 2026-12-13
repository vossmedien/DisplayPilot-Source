import Foundation

/// Moves clipboard entries between the ordinary history and the protected
/// vault. A move is lossless or does not happen at all: every check runs over
/// the complete selection before the first write, and the vault never evicts
/// or truncates on this path.
struct ClipboardProtectedTransfer: Sendable {
    let vault: any SensitiveClipboardVaultStoring
    let textExtractor: any ClipboardPlainTextExtracting
    let localDevice: LocalDeviceIdentity

    struct Plan: Sendable {
        struct Entry: Sendable {
            let itemID: String
            let text: String
            let title: String
            let sourceExtensionID: String
            let sourceWebURL: String?
            let convertsFormattedText: Bool
        }

        let entries: [Entry]

        var itemIDs: [String] { entries.map(\.itemID) }
        var convertsFormattedText: Bool { entries.contains(where: \.convertsFormattedText) }
    }

    enum TransferError: LocalizedError, Equatable {
        case nothingToMove
        case snippetsIncluded(count: Int)
        case incompatibleContent(count: Int)
        case textTooLong(count: Int)
        case embeddedMedia(count: Int)
        case vaultFull(freeSlots: Int, requested: Int)

        var errorDescription: String? {
            switch self {
            case .nothingToMove:
                return L10n.string("clipboard.protected.error.empty", "Es wurde nichts verschoben.")
            case .snippetsIncluded(let count):
                return L10n.plural(
                    "clipboard.protected.error.snippets",
                    count: count,
                    zero: "Snippets lassen sich nicht in den geschützten Bereich verschieben.",
                    one: "Ein Snippet lässt sich nicht in den geschützten Bereich verschieben.",
                    other: "%d Snippets lassen sich nicht in den geschützten Bereich verschieben."
                )
            case .incompatibleContent(let count):
                return L10n.plural(
                    "clipboard.protected.error.textOnly",
                    count: count,
                    zero: "Nur Textinhalte lassen sich in den geschützten Bereich verschieben.",
                    one: "Ein Eintrag ist kein reiner Text (Bild, Datei, Farbe oder gemischter Inhalt) und wurde nicht verschoben.",
                    other: "%d Einträge sind kein reiner Text (Bild, Datei, Farbe oder gemischter Inhalt) und wurden nicht verschoben."
                )
            case .textTooLong(let count):
                let limit = SensitiveClipboardVaultRecord.maximumTextCharacters
                return count == 1
                    ? L10n.format(
                        "clipboard.protected.error.tooLong.one",
                        "Ein Eintrag ist länger als %d Zeichen und wurde nicht gekürzt.",
                        limit
                    )
                    : L10n.format(
                        "clipboard.protected.error.tooLong.other",
                        "%d Einträge sind länger als %d Zeichen und wurden nicht gekürzt.",
                        count,
                        limit
                    )
            case .embeddedMedia(let count):
                return L10n.plural(
                    "clipboard.protected.error.embeddedMedia",
                    count: count,
                    zero: "Ein Eintrag enthält eingebettete Bilder oder Anhänge und wurde nicht verschoben.",
                    one: "Ein Eintrag enthält eingebettete Bilder oder Anhänge und wurde nicht verschoben.",
                    other: "%d Einträge enthalten eingebettete Bilder oder Anhänge und wurden nicht verschoben."
                )
            case .vaultFull(let freeSlots, let requested):
                return L10n.format(
                    "clipboard.protected.error.vaultFull",
                    "Im geschützten Bereich ist nicht genug Platz (frei: %d, zu verschieben: %d).",
                    freeSlots,
                    requested
                )
            }
        }
    }

    /// Validates the complete selection and prepares the exact texts to store.
    /// Nothing is written here; a throwing call means nothing happens.
    func makePlan(
        items: [ClipboardItem],
        snippetCount: Int,
        reason: String,
        willAuthenticate: @MainActor () throws -> Void = {}
    ) async throws -> Plan {
        if snippetCount > 0 { throw TransferError.snippetsIncluded(count: snippetCount) }
        guard !items.isEmpty else { throw TransferError.nothingToMove }

        let incompatible = items.filter { !Self.isTextOnly($0) }
        if !incompatible.isEmpty {
            throw TransferError.incompatibleContent(count: incompatible.count)
        }
        let withMedia = items.filter { Self.containsEmbeddedMedia($0) }
        if !withMedia.isEmpty {
            throw TransferError.embeddedMedia(count: withMedia.count)
        }

        var entries: [Plan.Entry] = []
        var tooLong = 0
        for item in items {
            guard let text = await textExtractor.text(from: item), !text.isEmpty else {
                throw TransferError.incompatibleContent(count: 1)
            }
            guard SensitiveClipboardVaultRecord.fitsUnboundedText(text) else {
                tooLong += 1
                continue
            }
            entries.append(Plan.Entry(
                itemID: item.id,
                text: text,
                title: item.customName?.value ?? item.title ?? item.kind.rawValue,
                sourceExtensionID: item.source.bundleIdentifier ?? "de.vossmedien.DisplayPilot",
                sourceWebURL: item.source.webURL,
                convertsFormattedText: item.kind == .richText
            ))
        }
        if tooLong > 0 { throw TransferError.textTooLong(count: tooLong) }
        guard !entries.isEmpty else { throw TransferError.nothingToMove }

        // Unlock before the capacity probe so an existing record is recognised
        // by content instead of counting as a new slot.
        if try await vault.recordsIfUnlocked() == nil {
            // The shelf must own the system prompt before it takes key focus.
            try await willAuthenticate()
            _ = try await vault.records(reason: reason)
        }
        let capacity = try await vault.moveCapacity(for: entries.map(\.text))
        guard capacity.fits else {
            throw TransferError.vaultFull(
                freeSlots: capacity.freeSlots,
                requested: capacity.newRecordCount
            )
        }
        return Plan(entries: entries)
    }

    /// Writes the planned records. Called only after `makePlan` succeeded.
    func write(
        _ plan: Plan,
        reason _: String
    ) async throws -> [SensitiveClipboardVaultRecord] {
        // One atomic vault write for the whole selection: a failure leaves the
        // vault exactly as it was, so no partial stack has to be undone.
        try await vault.saveForMove(plan.entries.map {
            SensitiveClipboardVaultMoveDraft(
                text: $0.text,
                title: $0.title,
                sourceExtensionID: $0.sourceExtensionID,
                sourceWebURL: $0.sourceWebURL
            )
        })
    }

    /// Removes the moved entries from the ordinary history in one atomic step.
    /// Both the shelf and the library use this path.
    func removeFromHistory(
        itemIDs: Set<String>,
        repository: any ClipboardRepositoryAccess
    ) async throws {
        guard !itemIDs.isEmpty else { return }
        _ = try await repository.deleteItems(ids: itemIDs)
    }

    /// Restores vault records into the ordinary history and returns the items.
    func historyItems(
        from records: [SensitiveClipboardVaultRecord]
    ) throws -> [ClipboardItem] {
        guard !records.isEmpty else { throw TransferError.nothingToMove }
        return records.map { record in
            ClipboardItem(
                kind: .text,
                representations: [ClipboardRepresentation(
                    typeIdentifier: "public.utf8-plain-text",
                    kind: .plainText,
                    data: Data(record.text.utf8)
                )],
                source: ClipboardSource(
                    bundleIdentifier: record.sourceExtensionID,
                    applicationName: nil,
                    deviceIdentifier: localDevice.identifier,
                    deviceName: localDevice.name,
                    confidence: .exact,
                    webURL: record.sourceWebURL
                ),
                occurredAt: record.createdAt,
                observedAt: Date(),
                sequence: 0,
                title: record.title,
                customName: record.customName,
                classifications: [.text]
            )
        }
    }
}
