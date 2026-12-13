import CryptoKit
import Foundation

public enum FileSHA256 {
    public static func hexadecimalDigest(
        of url: URL,
        chunkSize: Int = 1_048_576,
        cancellationCheck: () throws -> Void = {}
    ) throws -> String {
        guard chunkSize > 0 else {
            throw CocoaError(.fileReadUnknown)
        }
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        var hasher = SHA256()
        while true {
            try cancellationCheck()
            let data = try handle.read(upToCount: chunkSize) ?? Data()
            guard !data.isEmpty else { break }
            hasher.update(data: data)
        }
        try cancellationCheck()
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }
}
