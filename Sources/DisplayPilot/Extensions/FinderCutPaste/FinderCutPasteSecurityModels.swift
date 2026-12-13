import CryptoKit
import Foundation

struct FinderCutPasteFileSetDigest: Equatable, Sendable, CustomStringConvertible {
    let bytes: [UInt8]

    var description: String { "<redacted-file-set>" }
}

struct FinderCutPasteFocusFingerprint: Equatable, Sendable, CustomStringConvertible {
    let bytes: [UInt8]

    var description: String { "<redacted-focus>" }
}

struct FinderCutPastePasteboardSnapshot: Equatable, Sendable {
    let changeCount: Int
    let fileSetDigest: FinderCutPasteFileSetDigest?

    var containsFileURLs: Bool { fileSetDigest != nil }
}

struct FinderCutPasteFocusSnapshot: Equatable, Sendable {
    let context: FinderCutPasteFocusContext
    let finderProcessIdentifier: pid_t?
    let fingerprint: FinderCutPasteFocusFingerprint?
    let selectionDigest: FinderCutPasteFileSetDigest?

    static let outsideFinder = Self(
        context: .outsideFinder,
        finderProcessIdentifier: nil,
        fingerprint: nil,
        selectionDigest: nil
    )

    var isSecureFinderContent: Bool {
        context == .finderContent &&
            finderProcessIdentifier != nil &&
            fingerprint != nil
    }
}

struct FinderCutPasteSessionDigester: Sendable {
    private let salt: [UInt8]

    init(salt: [UInt8]? = nil) {
        if let salt {
            self.salt = salt
        } else {
            var generator = SystemRandomNumberGenerator()
            self.salt = (0..<32).map { _ in UInt8.random(in: .min ... .max, using: &generator) }
        }
    }

    func fileSetDigest(urls: [URL]) -> FinderCutPasteFileSetDigest? {
        let values = normalizedOrderedFileURLs(urls)
        guard !values.isEmpty else { return nil }
        return FinderCutPasteFileSetDigest(bytes: digest(label: "files", values: values))
    }

    func focusFingerprint(
        processIdentifier: pid_t,
        role: String,
        subrole: String?,
        isValueSettable: Bool?,
        elementIdentity: CFHashCode
    ) -> FinderCutPasteFocusFingerprint {
        let values = [
            String(processIdentifier), role, subrole ?? "",
            isValueSettable.map(String.init) ?? "unknown", String(elementIdentity)
        ]
        return FinderCutPasteFocusFingerprint(bytes: digest(label: "focus", values: values))
    }

    private func normalizedOrderedFileURLs(_ urls: [URL]) -> [String] {
        var seen: Set<String> = []
        return urls.compactMap { url in
            guard url.isFileURL else { return nil }
            let value = url.standardizedFileURL.absoluteString.precomposedStringWithCanonicalMapping
            return seen.insert(value).inserted ? value : nil
        }
    }

    private func digest(label: String, values: [String]) -> [UInt8] {
        var payload = Data(salt)
        append(Data(label.utf8), to: &payload)
        values.forEach { append(Data($0.utf8), to: &payload) }
        return Array(SHA256.hash(data: payload))
    }

    private func append(_ value: Data, to payload: inout Data) {
        let count = UInt64(value.count)
        for shift in stride(from: 56, through: 0, by: -8) {
            payload.append(UInt8(truncatingIfNeeded: count >> UInt64(shift)))
        }
        payload.append(value)
    }
}
