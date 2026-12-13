import Foundation
import RecorderCore

enum RecorderWebVTTTrack: String, CaseIterable, Sendable {
    case captions
    case chapters

    func contents(for document: RecorderProjectDocument) throws -> String {
        switch self {
        case .captions:
            try WebVTTWriter.captions(from: document.transcript.segments)
        case .chapters:
            try WebVTTWriter.chapters(from: document.chapters.chapters)
        }
    }

    func suggestedName(projectName: String, language: String) -> String {
        switch self {
        case .captions:
            let normalizedLanguage = language
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .replacingOccurrences(of: "/", with: "-")
            let suffix = normalizedLanguage.isEmpty ? "captions" : "captions-\(normalizedLanguage)"
            return "\(projectName)-\(suffix)"
        case .chapters:
            return "\(projectName)-chapters"
        }
    }
}

enum RecorderWebVTTFileWriter {
    static func write(
        track: RecorderWebVTTTrack,
        document: RecorderProjectDocument,
        to destination: URL
    ) throws {
        let contents = try track.contents(for: document)
        guard let data = contents.data(using: .utf8), !data.isEmpty else {
            throw RecorderWorkspaceError.projectLocationUnavailable
        }
        try data.write(to: destination, options: .atomic)
    }
}
