import Foundation

public enum PackagePathPolicy {
    public static func validate(_ path: String) throws {
        guard !path.isEmpty,
              !path.hasPrefix("/"),
              !path.hasPrefix("~"),
              !path.contains("\\"),
              !path.unicodeScalars.contains(where: { $0.value < 0x20 || $0.value == 0x7f })
        else {
            throw RecorderCoreError.unsafePackagePath(path)
        }
        let components = path.split(separator: "/", omittingEmptySubsequences: false)
        guard components.allSatisfy({ !$0.isEmpty && $0 != "." && $0 != ".." }) else {
            throw RecorderCoreError.unsafePackagePath(path)
        }
    }

    public static func resolvedURL(for path: String, below root: URL) throws -> URL {
        try validate(path)
        let standardizedRoot = root.standardizedFileURL
        let resolved = standardizedRoot.appendingPathComponent(path).standardizedFileURL
        guard resolved.path.hasPrefix(standardizedRoot.path + "/") else {
            throw RecorderCoreError.unsafePackagePath(path)
        }
        return resolved
    }
}
