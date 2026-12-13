import CoreGraphics
import Foundation

actor ScreenshotImageFileWriter {
    private let encoder: ScreenshotPNGEncoder

    init(encoder: ScreenshotPNGEncoder = ScreenshotPNGEncoder()) { self.encoder = encoder }

    nonisolated static func defaultFilename(now: Date = Date(), timeZone: TimeZone = .current) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = timeZone
        formatter.dateFormat = "dd.MM.yyyy HH-mm-ss"

        return "DisplayPilot Screenshot \(formatter.string(from: now)) \(UUID().uuidString.prefix(8)).png"
    }

    func discardDesktopSave(at url: URL) throws {
        try FileManager.default.removeItem(at: url)
    }

    func write(_ image: CGImage, to url: URL) async throws {
        let data = try await encoder.encode(image)
        try Task.checkCancellation()
        try data.write(to: url, options: [.atomic])
    }

    func writeToDesktop(_ image: CGImage) async throws -> URL {
        let manager = FileManager.default
        let desktop = try manager.url(for: .desktopDirectory, in: .userDomainMask, appropriateFor: nil, create: false)
        let staging = try manager.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: desktop, create: true)
        defer { try? manager.removeItem(at: staging) }
        let filename = Self.defaultFilename()
        let destination = desktop.appendingPathComponent(filename)
        let stagedImage = staging.appendingPathComponent("screenshot.png")
        try await write(image, to: stagedImage)
        try Task.checkCancellation()
        // Stage the complete PNG first; moving it also refuses to overwrite an existing file.
        try manager.moveItem(at: stagedImage, to: destination)
        return destination
    }
}
