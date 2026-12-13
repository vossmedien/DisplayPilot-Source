import Foundation

struct MultipartFileBuilder {
    private let boundary: String
    private let destinationURL: URL

    init(directory: URL = FileManager.default.temporaryDirectory) throws {
        boundary = "DisplayPilot-\(UUID().uuidString)"
        destinationURL = directory.appendingPathComponent("displaypilot-ai-\(UUID().uuidString).multipart")
        guard FileManager.default.createFile(atPath: destinationURL.path, contents: nil) else {
            throw RecorderAIError.invalidConfiguration("Could not create request body")
        }
    }

    var contentType: String { "multipart/form-data; boundary=\(boundary)" }
    var fileURL: URL { destinationURL }

    func write(
        fields: [(String, String)],
        fileField: String,
        sourceURL: URL,
        fileName: String,
        mimeType: String
    ) throws {
        let output = try FileHandle(forWritingTo: destinationURL)
        defer { try? output.close() }
        for (name, value) in fields {
            try output.write(contentsOf: Data(
                "--\(boundary)\r\nContent-Disposition: form-data; name=\"\(escaped(name))\"\r\n\r\n\(value)\r\n".utf8
            ))
        }
        try output.write(contentsOf: Data(
            "--\(boundary)\r\nContent-Disposition: form-data; name=\"\(escaped(fileField))\"; filename=\"\(escaped(fileName))\"\r\nContent-Type: \(mimeType)\r\n\r\n".utf8
        ))
        let input = try FileHandle(forReadingFrom: sourceURL)
        defer { try? input.close() }
        while let chunk = try input.read(upToCount: 1_024 * 1_024), !chunk.isEmpty {
            try output.write(contentsOf: chunk)
        }
        try output.write(contentsOf: Data("\r\n--\(boundary)--\r\n".utf8))
        try output.synchronize()
    }

    private func escaped(_ value: String) -> String {
        value.replacingOccurrences(of: "\"", with: "_").replacingOccurrences(of: "\r", with: "_").replacingOccurrences(of: "\n", with: "_")
    }
}
