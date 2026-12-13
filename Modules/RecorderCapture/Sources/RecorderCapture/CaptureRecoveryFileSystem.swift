import Foundation

public protocol CaptureRecoveryFileSystem: Sendable {
    func createDirectory(_ url: URL) throws
    func itemExists(_ url: URL) -> Bool
    func regularFileSize(_ url: URL) throws -> Int64
    func moveItem(at sourceURL: URL, to destinationURL: URL) throws
    func readData(from url: URL) throws -> Data
    func writeDataAtomically(_ data: Data, to url: URL) throws
}

public struct LocalCaptureRecoveryFileSystem: CaptureRecoveryFileSystem {
    public init() {}

    public func createDirectory(_ url: URL) throws {
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    }

    public func itemExists(_ url: URL) -> Bool {
        FileManager.default.fileExists(atPath: url.path)
    }

    public func regularFileSize(_ url: URL) throws -> Int64 {
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory), !isDirectory.boolValue else {
            throw CocoaError(.fileNoSuchFile)
        }
        let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
        return (attributes[.size] as? NSNumber)?.int64Value ?? 0
    }

    public func moveItem(at sourceURL: URL, to destinationURL: URL) throws {
        try FileManager.default.moveItem(at: sourceURL, to: destinationURL)
    }

    public func readData(from url: URL) throws -> Data {
        try Data(contentsOf: url, options: [.mappedIfSafe])
    }

    public func writeDataAtomically(_ data: Data, to url: URL) throws {
        try data.write(to: url, options: .atomic)
    }
}
