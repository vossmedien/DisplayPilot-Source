import CoreGraphics
import Foundation
import UniformTypeIdentifiers

struct ImageOriginalArtifact: Sendable {
    let image: CGImage
    let data: Data
    let typeIdentifier: String
}

struct ImageWorkflowInputs: Sendable {
    let directory: URL
    let files: [URL]
}

actor ImageWorkflowInputStorage {
    static let shared = ImageWorkflowInputStorage()
    private let encoder = ScreenshotPNGEncoder()

    func makeDirectory() throws -> URL {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("displaypilot-image-input-" + UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false,
                                              attributes: [.posixPermissions: 0o700])
        return directory
    }

    func imageFile(_ image: CGImage, original: ImageOriginalArtifact? = nil) async throws -> ImageWorkflowInputs {
        let data: Data
        let fileExtension: String
        if let original, image === original.image,
           let type = UTType(original.typeIdentifier), type.conforms(to: .image),
           let suffix = type.preferredFilenameExtension {
            data = original.data
            fileExtension = suffix
        } else {
            data = try await encoder.encode(image)
            fileExtension = "png"
        }
        try Task.checkCancellation()
        let directory = try makeDirectory()
        do {
            let file = directory.appendingPathComponent("DisplayPilot").appendingPathExtension(fileExtension)
            try data.write(to: file, options: [.atomic])
            try Task.checkCancellation()
            return .init(directory: directory, files: [file])
        } catch {
            try? FileManager.default.removeItem(at: directory)
            throw error
        }
    }

    func remove(_ directory: URL) {
        // Only our own ephemeral input groups may enter this cleanup path.
        guard directory.deletingLastPathComponent().standardizedFileURL == FileManager.default.temporaryDirectory.standardizedFileURL,
              directory.lastPathComponent.hasPrefix("displaypilot-image-input-") else { return }
        try? FileManager.default.removeItem(at: directory)
    }
}
