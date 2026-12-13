import AppKit
import Foundation
import UniformTypeIdentifiers

struct DiagnosticsReportFileService: Sendable {
    static func defaultFilename(now: Date = Date(), timeZone: TimeZone = .current) -> String {
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = timeZone
        formatter.dateFormat = "yyyy-MM-dd-HH-mm-ss"

        return "DisplayPilot-Diagnostics-\(formatter.string(from: now)).json"
    }

    static func write(reportText: String, to url: URL) throws {
        let data = Data(reportText.utf8)
        try data.write(to: url, options: [.atomic])
    }

    func export(reportText: String, to url: URL) throws {
        try Self.write(reportText: reportText, to: url)
    }
}

@MainActor
struct DiagnosticsReportPanelService {
    func exportURL(defaultFilename: String = DiagnosticsReportFileService.defaultFilename()) -> URL? {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = defaultFilename
        panel.canCreateDirectories = true

        guard panel.runModal() == .OK else {
            return nil
        }

        return panel.url
    }
}
