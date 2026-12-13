import Darwin
import Foundation

extension ProjectAssetService {
    /// Copies an NSItemProvider callback file before its temporary URL expires.
    /// The caller supplies a newly generated, non-existing path in its own temporary directory.
    @discardableResult
    nonisolated static func snapshotProviderInput(
        from providerURL: URL,
        to temporaryURL: URL,
        maximumByteCount: Int64 = ProjectAssetLimits.default.maximumOriginalBytes
    ) throws -> URL {
        guard maximumByteCount > 0, maximumByteCount <= ProjectAssetLimits.default.maximumOriginalBytes else {
            throw ProjectAssetError.inputTooLarge
        }
        let source = providerURL.standardizedFileURL
        let destination = temporaryURL.standardizedFileURL
        let fileManager = FileManager.default
        let sourceValues = try source.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey])
        guard sourceValues.isRegularFile == true else { throw ProjectAssetError.sourceUnavailable }
        guard sourceValues.isSymbolicLink != true else { throw ProjectAssetError.sourceIsSymlink }
        guard let sourceSize = sourceValues.fileSize else { throw ProjectAssetError.sourceUnavailable }
        guard Int64(sourceSize) <= maximumByteCount else { throw ProjectAssetError.inputTooLarge }
        let parent = destination.deletingLastPathComponent()
        let parentValues = try parent.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
        guard parentValues.isDirectory == true, parentValues.isSymbolicLink != true,
              destination.lastPathComponent == temporaryURL.lastPathComponent,
              !fileManager.fileExists(atPath: destination.path) else {
            throw ProjectAssetError.destinationUnavailable
        }

        let inputDescriptor = open(source.path, O_RDONLY | O_NOFOLLOW)
        guard inputDescriptor >= 0 else { throw ProjectAssetError.sourceUnavailable }
        var sourceStatus = stat()
        guard fstat(inputDescriptor, &sourceStatus) == 0,
              (sourceStatus.st_mode & mode_t(S_IFMT)) == mode_t(S_IFREG) else {
            close(inputDescriptor)
            throw ProjectAssetError.sourceUnavailable
        }
        let input = FileHandle(fileDescriptor: inputDescriptor, closeOnDealloc: true)
        defer { try? input.close() }
        let descriptor = open(destination.path, O_WRONLY | O_CREAT | O_EXCL, mode_t(S_IRUSR | S_IWUSR))
        guard descriptor >= 0 else { throw ProjectAssetError.destinationUnavailable }
        let output = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
        var completed = false
        defer {
            try? output.close()
            if !completed { try? fileManager.removeItem(at: destination) }
        }
        var copied: Int64 = 0
        while let data = try input.read(upToCount: 1_048_576), !data.isEmpty {
            copied += Int64(data.count)
            guard copied <= maximumByteCount else { throw ProjectAssetError.inputTooLarge }
            try output.write(contentsOf: data)
        }
        var completedStatus = stat()
        guard copied == Int64(sourceSize), fstat(inputDescriptor, &completedStatus) == 0,
              completedStatus.st_size == sourceStatus.st_size,
              completedStatus.st_mtimespec.tv_sec == sourceStatus.st_mtimespec.tv_sec,
              completedStatus.st_mtimespec.tv_nsec == sourceStatus.st_mtimespec.tv_nsec else {
            throw ProjectAssetError.sourceUnavailable
        }
        try output.synchronize()
        completed = true
        return destination
    }
}

extension Array where Element == URL {
    var uniqueStandardizedURLs: [URL] {
        reduce(into: [URL]()) { result, url in
            let standardized = url.standardizedFileURL
            if !result.contains(standardized) { result.append(standardized) }
        }
    }
}
