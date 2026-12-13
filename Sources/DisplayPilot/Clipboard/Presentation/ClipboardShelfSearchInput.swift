import Foundation

enum ClipboardShelfSearchInput {
    static let maximumLength = 500

    static func editingValue(_ value: String) -> String {
        String(value.prefix(maximumLength))
    }

    /// Sanitizes text that has been committed by a paste operation. Marked text
    /// is deliberately not passed here: IME composition must remain lossless
    /// until AppKit commits it.
    static func committedPastedValue(_ value: String) -> String {
        let singleLine = value
            .replacingOccurrences(of: "\r\n", with: " ")
            .replacingOccurrences(of: "\r", with: " ")
            .replacingOccurrences(of: "\n", with: " ")
            .replacingOccurrences(of: "\t", with: " ")
        var printableScalars = String.UnicodeScalarView()
        for scalar in singleLine.unicodeScalars {
            guard !CharacterSet.controlCharacters.contains(scalar) else { continue }
            printableScalars.append(scalar)
        }
        return editingValue(String(printableScalars))
    }

    static func normalized(_ value: String) -> String {
        committedPastedValue(value).precomposedStringWithCanonicalMapping
    }

    /// Maps field-editor UTF-16 selections through the same single-line and
    /// length transformation as committed input. Replacing the editor string
    /// without restoring these ranges moves the caret to the end.
    static func selectionRangesAfterCommit(
        in value: String,
        selectedRanges: [NSRange]
    ) -> [NSRange] {
        let source = value as NSString
        let committedLength = (committedPastedValue(value) as NSString).length
        return selectedRanges.map { range in
            let lowerBound = min(max(0, range.location), source.length)
            let upperBound = min(max(lowerBound, NSMaxRange(range)), source.length)
            let committedLower = committedUTF16Length(of: source.substring(to: lowerBound))
            let committedUpper = committedUTF16Length(of: source.substring(to: upperBound))
            let location = min(committedLower, committedLength)
            let end = min(max(location, committedUpper), committedLength)
            return NSRange(location: location, length: end - location)
        }
    }

    private static func committedUTF16Length(of value: String) -> Int {
        (committedPastedValue(value) as NSString).length
    }
}
