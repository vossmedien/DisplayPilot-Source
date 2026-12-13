import AppKit
import UniformTypeIdentifiers

@MainActor
enum ImageDropLoader {
    static let acceptedTypes = [UTType.fileURL.identifier, UTType.image.identifier]

    static func load(_ providers: [NSItemProvider]) async throws -> ImageWorkflowInputs {
        guard !providers.isEmpty, providers.count <= 8 else { throw ImageReferenceError.capacityReached }
        let directory = try await ImageWorkflowInputStorage.shared.makeDirectory()
        do {
            var files: [URL] = []
            for (index, provider) in providers.enumerated() {
                try Task.checkCancellation()
                files.append(try await load(provider, index: index, directory: directory))
            }
            try Task.checkCancellation()
            return .init(directory: directory, files: files)
        } catch {
            await ImageWorkflowInputStorage.shared.remove(directory)
            throw error
        }
    }

    private static func load(_ provider: NSItemProvider, index: Int, directory: URL) async throws -> URL {
        let reply = ImageDropReply()
        let isFileURL = provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier)
        let imageType = provider.registeredTypeIdentifiers.first { UTType($0)?.conforms(to: .image) == true }
        guard isFileURL || imageType != nil else { throw ImageReferenceError.unavailable }
        let suggested = provider.suggestedName.map { URL(fileURLWithPath: $0).lastPathComponent }
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                reply.install(continuation)
                if isFileURL {
                    provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, error in
                        guard !reply.isCancelled else { return }
                        let url: URL?
                        if let value = item as? URL { url = value }
                        else if let data = item as? Data { url = URL(dataRepresentation: data, relativeTo: nil) }
                        else { url = nil }
                        Self.snapshot(url, error: error, directory: directory, index: index, name: nil, reply: reply)
                    }
                } else if let imageType {
                    let progress = provider.loadFileRepresentation(forTypeIdentifier: imageType) { url, error in
                        Self.snapshot(url, error: error, directory: directory, index: index, name: suggested, reply: reply)
                    }
                    reply.attach(progress)
                }
                // A provider that never calls back must not leave the app waiting forever.
                DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 45) { reply.cancel() }
            }
        } onCancel: { reply.cancel() }
    }

    private nonisolated static func snapshot(
        _ url: URL?, error: Error?, directory: URL, index: Int, name: String?, reply: ImageDropReply
    ) {
        guard !reply.isCancelled else { return }
        do {
            guard error == nil, let url, url.isFileURL else { throw ImageReferenceError.unavailable }
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            var filename = name.flatMap { $0.isEmpty ? nil : $0 } ?? url.lastPathComponent
            if URL(fileURLWithPath: filename).pathExtension.isEmpty, !url.pathExtension.isEmpty {
                filename += "." + url.pathExtension
            }
            let itemDirectory = directory.appendingPathComponent(String(index), isDirectory: true)
            try FileManager.default.createDirectory(at: itemDirectory, withIntermediateDirectories: false,
                                                    attributes: [.posixPermissions: 0o700])
            let destination = itemDirectory.appendingPathComponent(filename)
            // Foundation's temporary URL is valid only during this callback: copy now, not in a later Task.
            _ = try ProjectAssetService.snapshotProviderInput(from: url, to: destination)
            guard !reply.isCancelled else { return }
            reply.finish(.success(destination))
        } catch { reply.finish(.failure(error)) }
    }
}
