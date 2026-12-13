import Foundation

public enum DPVideoPackageValidator {
    public static func validate(
        directory: URL,
        limits: DPVideoPackageLimits = DPVideoPackageLimits()
    ) throws -> DPVideoManifest {
        let rootValues = try directory.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
        guard rootValues.isDirectory == true, rootValues.isSymbolicLink != true else {
            throw RecorderCoreError.invalidProjectPath(directory.path)
        }
        let manifest: DPVideoManifest = try decode("manifest.json", below: directory)
        guard manifest.schemaVersion == DPVideoManifest.currentSchemaVersion,
              manifest.revision > 0,
              manifest.durationMs > 0,
              !manifest.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              !manifest.language.isEmpty,
              validProvenanceValue(manifest.appVersion),
              validProvenanceValue(manifest.appBuild),
              validProvenanceValue(manifest.sourceCommit),
              !manifest.files.captionsByLanguage.isEmpty,
              !manifest.files.thumbnails.isEmpty
        else { throw RecorderCoreError.invalidManifestReference("manifest.json") }
        guard manifest.files.video == "video.mp4",
              manifest.files.transcript == "transcript.json",
              manifest.files.chapters == "chapters.json",
              manifest.files.chaptersVTT == "chapters.vtt",
              manifest.files.poster == "poster.jpg",
              manifest.files.captionsByLanguage.allSatisfy({ language, path in
                  path == "captions.\(language).vtt"
              }),
              manifest.files.thumbnails.allSatisfy({ $0.hasPrefix("thumbnails/") })
        else { throw RecorderCoreError.invalidManifestReference("portable layout") }

        let referenced = ["manifest.json"] + manifest.files.allPaths
        try requireUnique(referenced)
        for path in referenced { try PackagePathPolicy.validate(path) }
        let checksums: DPVideoChecksums = try decode("checksums.json", below: directory)
        guard checksums.algorithm.lowercased() == "sha256" else {
            throw RecorderCoreError.invalidManifestReference("checksums.json")
        }
        let files = try inventory(directory: directory, limits: limits)
        let expected = Set(referenced + ["checksums.json"])
        for path in expected where files[path] == nil {
            throw RecorderCoreError.missingRequiredFile(path)
        }
        if let unexpected = Set(files.keys).subtracting(expected).sorted().first {
            throw RecorderCoreError.unexpectedPackageFile(unexpected)
        }
        guard Set(checksums.files.keys) == Set(referenced) else {
            throw RecorderCoreError.invalidManifestReference("checksum coverage")
        }
        for path in referenced {
            let url = try PackagePathPolicy.resolvedURL(for: path, below: directory)
            let actual = try FileSHA256.hexadecimalDigest(of: url)
            guard checksums.files[path]?.lowercased() == actual else {
                throw RecorderCoreError.checksumMismatch(path)
            }
        }
        return manifest
    }

    public static func checksums(
        for payloadPaths: [String],
        below directory: URL
    ) throws -> DPVideoChecksums {
        try requireUnique(payloadPaths)
        var result: [String: String] = [:]
        for path in payloadPaths.sorted() {
            let url = try PackagePathPolicy.resolvedURL(for: path, below: directory)
            result[path] = try FileSHA256.hexadecimalDigest(of: url)
        }
        return DPVideoChecksums(files: result)
    }

    private static func inventory(
        directory: URL,
        limits: DPVideoPackageLimits
    ) throws -> [String: Int64] {
        guard let enumerator = FileManager.default.enumerator(
            at: directory,
            includingPropertiesForKeys: [
                .isDirectoryKey,
                .isRegularFileKey,
                .isSymbolicLinkKey,
                .fileSizeKey
            ],
            options: []
        ) else { throw RecorderCoreError.invalidProjectPath(directory.path) }
        var files: [String: Int64] = [:]
        var totalBytes: Int64 = 0
        for case let url as URL in enumerator {
            let path = String(url.standardizedFileURL.path.dropFirst(directory.standardizedFileURL.path.count + 1))
            try PackagePathPolicy.validate(path)
            let values = try url.resourceValues(forKeys: [
                .isDirectoryKey,
                .isRegularFileKey,
                .isSymbolicLinkKey,
                .fileSizeKey
            ])
            if values.isSymbolicLink == true {
                throw RecorderCoreError.unexpectedPackageFile(path)
            }
            if values.isDirectory == true { continue }
            guard values.isRegularFile == true else {
                throw RecorderCoreError.unexpectedPackageFile(path)
            }
            let size = Int64(values.fileSize ?? 0)
            guard size <= limits.maximumSingleFileBytes else {
                throw RecorderCoreError.invalidManifestReference("file too large: \(path)")
            }
            files[path] = size
            totalBytes += size
            guard files.count <= limits.maximumFileCount,
                  totalBytes <= limits.maximumTotalBytes
            else { throw RecorderCoreError.invalidManifestReference("package limits") }
        }
        return files
    }

    private static func decode<T: Decodable>(_ path: String, below directory: URL) throws -> T {
        let url = try PackagePathPolicy.resolvedURL(for: path, below: directory)
        guard FileManager.default.fileExists(atPath: url.path) else {
            throw RecorderCoreError.missingRequiredFile(path)
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode(T.self, from: Data(contentsOf: url, options: .mappedIfSafe))
    }

    private static func requireUnique<T: Hashable>(_ values: [T]) throws {
        guard Set(values).count == values.count else {
            throw RecorderCoreError.duplicateIdentifier(String(describing: values))
        }
    }

    private static func validProvenanceValue(_ value: String) -> Bool {
        let normalized = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return value == normalized && !normalized.isEmpty && normalized.count <= 64
    }
}
