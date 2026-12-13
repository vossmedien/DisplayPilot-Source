import Foundation

extension L10n {
    /// A separate table keeps concurrent feature translation edits independent.
    static func agent(_ key: String, _ fallback: String) -> String {
        LocalizationStressMode.current.apply(to: NSLocalizedString(
            key, tableName: "ClipboardAgent", bundle: resourceBundle, value: fallback, comment: ""
        ))
    }
}
