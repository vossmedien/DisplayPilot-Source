import CryptoKit
import Foundation
import Testing
@testable import RecorderCore

@Suite("Portable dpvideo package")
struct DPVideoPackageValidatorTests {
    @Test("A complete staged package validates every payload checksum")
    func validPackage() throws {
        let fixture = try makePackage()
        defer { try? FileManager.default.removeItem(at: fixture.directory) }

        let validated = try DPVideoPackageValidator.validate(directory: fixture.directory)

        #expect(validated == fixture.manifest)
    }

    @Test("Tampered media fails closed")
    func tamperedMedia() throws {
        let fixture = try makePackage()
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        try Data("tampered".utf8).write(
            to: fixture.directory.appendingPathComponent(fixture.manifest.files.video),
            options: .atomic
        )

        #expect(throws: RecorderCoreError.checksumMismatch("video.mp4")) {
            try DPVideoPackageValidator.validate(directory: fixture.directory)
        }
    }

    @Test("Unreferenced payload files fail closed")
    func unexpectedFile() throws {
        let fixture = try makePackage()
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        try Data("orphan".utf8).write(to: fixture.directory.appendingPathComponent("orphan.txt"))

        #expect(throws: RecorderCoreError.unexpectedPackageFile("orphan.txt")) {
            try DPVideoPackageValidator.validate(directory: fixture.directory)
        }
    }

    @Test("Symbolic links fail closed even when their target is a regular file")
    func symbolicLink() throws {
        let fixture = try makePackage()
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        let outside = FileManager.default.temporaryDirectory
            .appendingPathComponent("dpvideo-outside-\(UUID().uuidString).txt")
        defer { try? FileManager.default.removeItem(at: outside) }
        try Data("outside".utf8).write(to: outside)
        try FileManager.default.createSymbolicLink(
            at: fixture.directory.appendingPathComponent("escape.txt"),
            withDestinationURL: outside
        )

        #expect(throws: RecorderCoreError.unexpectedPackageFile("escape.txt")) {
            try DPVideoPackageValidator.validate(directory: fixture.directory)
        }
    }

    @Test("File hashing remains chunked and byte exact")
    func chunkedHashing() throws {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("hash-\(UUID().uuidString).bin")
        defer { try? FileManager.default.removeItem(at: url) }
        let data = Data(repeating: 0xA5, count: 3 * 1_024 * 1_024 + 17)
        try data.write(to: url)
        let expected = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()

        #expect(try FileSHA256.hexadecimalDigest(of: url, chunkSize: 1_003) == expected)
    }

    private func makePackage() throws -> (directory: URL, manifest: DPVideoManifest) {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("dpvideo-\(UUID().uuidString)")
        try FileManager.default.createDirectory(
            at: directory.appendingPathComponent("thumbnails"),
            withIntermediateDirectories: true
        )
        let files = DPVideoFileReferences(
            captionsByLanguage: ["de": "captions.de.vtt"],
            thumbnails: ["thumbnails/0001.jpg", "thumbnails/0002.jpg"]
        )
        let manifest = DPVideoManifest(
            videoID: UUID(uuidString: "20000000-0000-0000-0000-000000000001")!,
            revision: 1,
            title: "Schulung",
            description: "Synthetische QA-Fixture",
            language: "de",
            durationMs: 30_000,
            exportedAt: Date(timeIntervalSince1970: 1_800_000_000),
            appVersion: "1.0.0",
            appBuild: "500",
            sourceCommit: String(repeating: "a", count: 40),
            files: files
        )
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(manifest).write(to: directory.appendingPathComponent("manifest.json"))
        for path in files.allPaths {
            let url = try PackagePathPolicy.resolvedURL(for: path, below: directory)
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data("fixture:\(path)".utf8).write(to: url)
        }
        let payload = ["manifest.json"] + files.allPaths
        let checksums = try DPVideoPackageValidator.checksums(for: payload, below: directory)
        try encoder.encode(checksums).write(to: directory.appendingPathComponent("checksums.json"))
        return (directory, manifest)
    }
}
