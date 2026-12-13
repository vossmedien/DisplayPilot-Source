import Foundation

public protocol StreamingExportFileSystem: Sendable {
    func createDirectory(_ url: URL) throws
    func itemExists(_ url: URL) -> Bool
    func removeItem(_ url: URL) throws
    func moveItem(at sourceURL: URL, to destinationURL: URL) throws
    func regularFileSize(_ url: URL) throws -> Int64
    func writeDataAtomically(_ data: Data, to url: URL) throws
    func copyFileStreaming(
        from sourceURL: URL,
        to destinationURL: URL,
        maximumBytes: Int64,
        chunkSize: Int,
        cancellation: any ExportCancellationChecking
    ) throws -> Int64
}

public struct LocalStreamingExportFileSystem: StreamingExportFileSystem {
    public init() {}

    public func createDirectory(_ url: URL) throws {
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    }

    public func itemExists(_ url: URL) -> Bool {
        FileManager.default.fileExists(atPath: url.path)
    }

    public func removeItem(_ url: URL) throws {
        try FileManager.default.removeItem(at: url)
    }

    public func moveItem(at sourceURL: URL, to destinationURL: URL) throws {
        try FileManager.default.moveItem(at: sourceURL, to: destinationURL)
    }

    public func regularFileSize(_ url: URL) throws -> Int64 {
        let values = try url.resourceValues(forKeys: [
            .isRegularFileKey,
            .isSymbolicLinkKey,
            .fileSizeKey
        ])
        guard values.isRegularFile == true, values.isSymbolicLink != true else {
            throw StreamingExportFileSystemError.notRegularFile(url.path)
        }
        return Int64(values.fileSize ?? 0)
    }

    public func writeDataAtomically(_ data: Data, to url: URL) throws {
        try data.write(to: url, options: .atomic)
    }

    public func copyFileStreaming(
        from sourceURL: URL,
        to destinationURL: URL,
        maximumBytes: Int64,
        chunkSize: Int = 1_048_576,
        cancellation: any ExportCancellationChecking
    ) throws -> Int64 {
        guard maximumBytes > 0 else {
            throw StreamingExportFileSystemError.invalidMaximumBytes(maximumBytes)
        }
        guard chunkSize > 0 else {
            throw StreamingExportFileSystemError.invalidChunkSize(chunkSize)
        }
        let sourceSize = try regularFileSize(sourceURL)
        guard sourceSize <= maximumBytes else {
            throw StreamingExportFileSystemError.fileTooLarge(sourceURL.path, sourceSize)
        }
        guard !itemExists(destinationURL) else {
            throw StreamingExportFileSystemError.destinationExists(destinationURL.path)
        }
        let input = try FileHandle(forReadingFrom: sourceURL)
        guard FileManager.default.createFile(atPath: destinationURL.path, contents: nil) else {
            try? input.close()
            throw StreamingExportFileSystemError.cannotCreateFile(destinationURL.path)
        }
        let output: FileHandle
        do {
            output = try FileHandle(forWritingTo: destinationURL)
        } catch {
            try? input.close()
            try? FileManager.default.removeItem(at: destinationURL)
            throw error
        }
        do {
            var copiedBytes: Int64 = 0
            while true {
                try cancellation.checkCancellation()
                let data = try input.read(upToCount: chunkSize) ?? Data()
                guard !data.isEmpty else { break }
                let (nextByteCount, overflow) = copiedBytes.addingReportingOverflow(Int64(data.count))
                guard !overflow, nextByteCount <= maximumBytes else {
                    throw StreamingExportFileSystemError.fileTooLarge(sourceURL.path, nextByteCount)
                }
                try output.write(contentsOf: data)
                copiedBytes = nextByteCount
            }
            try output.synchronize()
            try input.close()
            try output.close()
            return copiedBytes
        } catch {
            try? input.close()
            try? output.close()
            try? FileManager.default.removeItem(at: destinationURL)
            throw error
        }
    }
}

public enum StreamingExportFileSystemError: Error, Equatable, Sendable {
    case notRegularFile(String)
    case invalidMaximumBytes(Int64)
    case invalidChunkSize(Int)
    case fileTooLarge(String, Int64)
    case destinationExists(String)
    case cannotCreateFile(String)
}
