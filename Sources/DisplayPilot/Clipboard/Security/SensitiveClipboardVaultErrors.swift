import Foundation

enum SensitiveClipboardVaultError: LocalizedError {
    case authenticationUnavailable
    case authenticationFailed
    case keychain(OSStatus)
    case invalidKey
    case invalidData
    case storageLimit
    case storageFull(freeSlots: Int)
    case contentTooLarge
    case captureLimitReached
    /// The legacy vault is full, so an explicit save cannot add another entry.
    case savedRecordsFull

    var errorDescription: String? {
        switch self {
        case .authenticationUnavailable:
            L10n.string(
                "clipboard.vault.error.unavailable",
                "Touch ID oder das Mac-Anmeldepasswort ist nicht verfügbar."
            )
        case .authenticationFailed:
            L10n.string("clipboard.vault.error.auth", "Der geschützte Tresor wurde nicht entsperrt.")
        case .keychain:
            L10n.string(
                "clipboard.vault.error.keychain",
                "Der Tresorschlüssel konnte nicht aus dem Schlüsselbund gelesen werden."
            )
        case .invalidKey, .invalidData:
            L10n.string(
                "clipboard.vault.error.data",
                "Der geschützte Tresor ist beschädigt oder nicht lesbar."
            )
        case .storageLimit:
            L10n.string("clipboard.vault.error.limit", "Der geschützte Tresor hat sein Speicherlimit erreicht.")
        case .storageFull(let freeSlots):
            L10n.plural(
                "clipboard.vault.error.full",
                count: freeSlots,
                zero: "Der geschützte Bereich ist voll. Es ist kein Platz frei.",
                one: "Der geschützte Bereich hat nur noch einen freien Platz.",
                other: "Der geschützte Bereich hat nur noch %d freie Plätze."
            )
        case .contentTooLarge:
            L10n.format(
                "clipboard.vault.error.tooLong",
                "Der Eintrag ist länger als %d Zeichen und kann nicht unverändert geschützt werden.",
                SensitiveClipboardVaultRecord.maximumTextCharacters
            )
        case .captureLimitReached:
            // The vault may be locked here, so it cannot be known whether the
            // same text is already stored. The wording must not claim it was
            // skipped as an automatic capture.
            L10n.string(
                "clipboard.vault.error.captureFull",
                "Der geschützte Bereich ist voll. Der Inhalt wurde nicht neu geschützt und kann bereits vorhanden sein."
            )
        case .savedRecordsFull:
            L10n.string(
                "clipboard.vault.error.savedFull",
                "Der geschützte Bereich ist voll. Der Eintrag wurde nicht gespeichert."
            )
        }
    }
}
