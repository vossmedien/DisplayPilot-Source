import CryptoKit
import Foundation

enum ProjectTemplateBoundedFileReader {
    static func read(from url: URL, maximumByteCount: Int) throws -> Data {
        let values = try url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey])
        guard values.isSymbolicLink != true, values.isRegularFile == true,
              let size = values.fileSize, size <= maximumByteCount else {
            throw ProjectTemplateError.invalidTemplate
        }
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        let data = try handle.read(upToCount: maximumByteCount + 1) ?? Data()
        guard data.count <= maximumByteCount else { throw ProjectTemplateError.invalidTemplate }
        return data
    }
}

struct ProjectTemplateTreeIntegrity {
    let fileManager: FileManager

    func verify(root: URL, receipt: ProjectTemplateCreationReceipt) throws {
        guard fileManager.fileExists(atPath: root.path) else { throw ProjectTemplateError.undoUnavailable }
        var expected = [String: ProjectTemplateManifestEntry]()
        for entry in receipt.manifest {
            guard expected[entry.relativePath] == nil else { throw ProjectTemplateError.undoRefusedBecauseChanged(root.path) }
            expected[entry.relativePath] = entry
        }
        var observed = 0
        try verifyEntry(root, path: "", expected: expected, observed: &observed)
        guard let entries = fileManager.enumerator(
            at: root,
            includingPropertiesForKeys: [.isDirectoryKey, .isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey],
            options: []
        ) else { throw ProjectTemplateError.undoRefusedBecauseChanged(root.path) }
        let rootPath = root.path.hasSuffix("/") ? root.path : root.path + "/"
        while let child = entries.nextObject() as? URL {
            let path = child.standardizedFileURL.path
            guard path.hasPrefix(rootPath) else { throw ProjectTemplateError.undoRefusedBecauseChanged(root.path) }
            try verifyEntry(child, path: String(path.dropFirst(rootPath.count)), expected: expected, observed: &observed)
        }
        guard observed == expected.count else { throw ProjectTemplateError.undoRefusedBecauseChanged(root.path) }
    }

    private func verifyEntry(
        _ url: URL,
        path: String,
        expected: [String: ProjectTemplateManifestEntry],
        observed: inout Int
    ) throws {
        try checkCancellation()
        observed += 1
        guard observed <= expected.count, let entry = expected[path] else {
            throw ProjectTemplateError.undoRefusedBecauseChanged(path)
        }
        let values = try url.resourceValues(forKeys: [.isDirectoryKey, .isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey])
        guard values.isSymbolicLink != true else { throw ProjectTemplateError.undoRefusedBecauseChanged(path) }
        if entry.kind == .directory {
            guard values.isDirectory == true, entry.byteCount == 0, entry.sha256 == nil,
                  inode(of: url) == entry.inode else { throw ProjectTemplateError.undoRefusedBecauseChanged(path) }
            return
        }
        guard entry.kind == .textFile, values.isRegularFile == true,
              let size = values.fileSize, size == entry.byteCount,
              inode(of: url) == entry.inode else {
            throw ProjectTemplateError.undoRefusedBecauseChanged(path)
        }
        let data = try ProjectTemplateBoundedFileReader.read(from: url, maximumByteCount: entry.byteCount)
        let hash = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        guard data.count == entry.byteCount, hash == entry.sha256 else {
            throw ProjectTemplateError.undoRefusedBecauseChanged(path)
        }
    }

    private func inode(of url: URL) -> UInt64? {
        (try? fileManager.attributesOfItem(atPath: url.path)[.systemFileNumber] as? NSNumber)?.uint64Value
    }

    private func checkCancellation() throws {
        guard !Task.isCancelled else { throw ProjectTemplateError.cancelled }
    }
}
