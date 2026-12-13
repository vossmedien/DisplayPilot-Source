import Foundation

struct ClipboardStorageLocations: Equatable, Sendable {
    var rootDirectory: URL
    var databaseURL: URL
    var blobDirectory: URL

    static func applicationSupport(fileManager: FileManager = .default) throws -> ClipboardStorageLocations {
        let base = try fileManager.url(
            for: .applicationSupportDirectory,
            in: .userDomainMask,
            appropriateFor: nil,
            create: true
        )
        let root = base.appendingPathComponent("DisplayPilot/Clipboard", isDirectory: true)
        return ClipboardStorageLocations(
            rootDirectory: root,
            databaseURL: root.appendingPathComponent("clipboard.sqlite3"),
            blobDirectory: root.appendingPathComponent("Blobs", isDirectory: true)
        )
    }

    static func temporary(root: URL) -> ClipboardStorageLocations {
        ClipboardStorageLocations(
            rootDirectory: root,
            databaseURL: root.appendingPathComponent("clipboard.sqlite3"),
            blobDirectory: root.appendingPathComponent("Blobs", isDirectory: true)
        )
    }
}
