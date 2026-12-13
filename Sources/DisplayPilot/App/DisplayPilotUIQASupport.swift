import AppKit
import CryptoKit
import Foundation
import UniformTypeIdentifiers

final class DisplayPilotUIQAFileKeyStore: ClipboardKeyStoring, @unchecked Sendable {
    private let fileURL: URL
    private let lock = NSLock()
    private var values: [ClipboardKeyIdentifier: Data]

    init(fileURL: URL) {
        self.fileURL = fileURL
        guard let data = try? Data(contentsOf: fileURL),
              let persisted = try? PropertyListDecoder().decode([String: Data].self, from: data)
        else {
            values = [:]
            return
        }
        values = Dictionary(uniqueKeysWithValues: persisted.compactMap { key, value in
            ClipboardKeyIdentifier(rawValue: key).map { ($0, value) }
        })
    }

    func data(for identifier: ClipboardKeyIdentifier) async throws -> Data? {
        lock.withLock { values[identifier] }
    }

    func setData(_ data: Data, for identifier: ClipboardKeyIdentifier) async throws {
        try lock.withLock {
            values[identifier] = data
            try persistLocked()
        }
    }

    func removeData(for identifier: ClipboardKeyIdentifier) async throws {
        try lock.withLock {
            values.removeValue(forKey: identifier)
            try persistLocked()
        }
    }

    private func persistLocked() throws {
        try FileManager.default.createDirectory(
            at: fileURL.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        let persisted = Dictionary(uniqueKeysWithValues: values.map { identifier, value in
            (identifier.rawValue, value)
        })
        let data = try PropertyListEncoder().encode(persisted)
        try data.write(to: fileURL, options: [.atomic])
        try FileManager.default.setAttributes(
            [.posixPermissions: 0o600],
            ofItemAtPath: fileURL.path
        )
    }
}

@MainActor
final class DisplayPilotUIQANoopClipboardCaptureSession: ClipboardCaptureSessioning {
    func start() async throws {}
    func update(settings: ClipboardSettings) async {}
    func stop() async {}
}

struct DisplayPilotUIQANoopClipboardPasteService: ClipboardPasting {
    let repositoryProvider: ClipboardRepositoryProvider

    func paste(
        _ item: ClipboardItem,
        to destination: PasteDestinationContext,
        asPlainText: Bool,
        dismissOverlay: @escaping @MainActor @Sendable () async -> Void
    ) async throws {
        await dismissOverlay()
    }

    func copyOnly(_ item: ClipboardItem, asPlainText: Bool) async throws {}

    func copyGenerated(_ item: ClipboardItem, asPlainText: Bool) async throws {
        let repository = try await MainActor.run {
            try repositoryProvider.repository()
        }
        try await repository.prepare()
        _ = try await repository.upsert(item)
        await MainActor.run {
            NotificationCenter.default.post(name: .displayPilotClipboardLibraryDidChange, object: nil)
        }
    }
}

enum DisplayPilotUIQAError: Error {
    case imageEncodingFailed
    case clipboardHygieneAssessmentFailed
}
