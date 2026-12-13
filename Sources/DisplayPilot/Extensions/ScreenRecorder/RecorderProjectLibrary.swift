import Foundation
import RecorderCore

struct RecorderProjectLibraryScanResult: Equatable, Sendable {
    var projects: [RecorderProjectListItem]
    var unreadableProjectCount: Int
}

struct RecorderProjectLibrary: @unchecked Sendable {
    typealias TrashHandler = @Sendable (URL) throws -> URL?

    let fileManager: FileManager
    let projectStore: RecorderProjectStore
    private let configuredRootDirectory: URL?
    private let trashHandler: TrashHandler

    init(
        fileManager: FileManager = .default,
        projectStore: RecorderProjectStore = RecorderProjectStore(),
        rootDirectory: URL? = nil,
        trashHandler: @escaping TrashHandler = RecorderProjectLibrary.moveToSystemTrash
    ) {
        self.fileManager = fileManager
        self.projectStore = projectStore
        configuredRootDirectory = rootDirectory?.standardizedFileURL
        self.trashHandler = trashHandler
    }

    func rootDirectory() throws -> URL {
        let root: URL
        if let configuredRootDirectory {
            root = configuredRootDirectory
        } else {
            guard let support = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else {
                throw RecorderWorkspaceError.projectLocationUnavailable
            }
            root = support
                .appendingPathComponent("DisplayPilot", isDirectory: true)
                .appendingPathComponent("Recorder", isDirectory: true)
                .appendingPathComponent("Projects", isDirectory: true)
        }
        try fileManager.createDirectory(at: root, withIntermediateDirectories: true)
        return root
    }

    func newBundleURL(projectID: UUID, date: Date = Date()) throws -> URL {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd-HHmmss"
        return try rootDirectory().appendingPathComponent(
            "Aufnahme-\(formatter.string(from: date))-\(projectID.uuidString.prefix(8)).displaypilotproject",
            isDirectory: true
        )
    }

    func scan(reconcileAbandonedCaptures: Bool = true) async throws -> RecorderProjectLibraryScanResult {
        let root = try rootDirectory()
        let urls = try fileManager.contentsOfDirectory(
            at: root,
            includingPropertiesForKeys: [.contentModificationDateKey, .isDirectoryKey],
            options: [.skipsHiddenFiles]
        )
        var result: [RecorderProjectListItem] = []
        var unreadableProjectCount = 0
        for url in urls where url.pathExtension.lowercased() == RecorderProjectLayout.bundleExtension {
            let document: RecorderProjectDocument
            var recoveryCheckFailed = false
            if reconcileAbandonedCaptures {
                do {
                    document = try await RecorderCaptureRecoveryService.shared
                        .loadReconcilingAbandonedCapture(at: url, projectStore: projectStore)
                } catch {
                    // Keep the last committed project readable, but never hide
                    // that newer recovery media could not be reconciled.
                    recoveryCheckFailed = true
                    guard let loaded = try? await projectStore.load(from: url) else {
                        unreadableProjectCount += 1
                        continue
                    }
                    document = loaded
                }
            } else if let loaded = try? await projectStore.load(from: url) {
                document = loaded
            } else {
                unreadableProjectCount += 1
                continue
            }
            let values = try? url.resourceValues(forKeys: [.contentModificationDateKey])
            result.append(RecorderProjectListItem(
                id: document.manifest.projectID,
                title: url.deletingPathExtension().lastPathComponent,
                url: url,
                modifiedAt: values?.contentModificationDate ?? document.manifest.modifiedAt,
                durationMs: document.manifest.timeline.durationMs,
                isRecoverable: document.recovery.isIncompleteCapture,
                recoveryCheckFailed: recoveryCheckFailed
            ))
        }
        return RecorderProjectLibraryScanResult(
            projects: result.sorted { $0.modifiedAt > $1.modifiedAt },
            unreadableProjectCount: unreadableProjectCount
        )
    }

    @discardableResult
    func moveToTrash(_ project: RecorderProjectListItem) async throws -> URL? {
        let root = try rootDirectory().standardizedFileURL
        let candidate = project.url.standardizedFileURL
        guard candidate.pathExtension.lowercased() == RecorderProjectLayout.bundleExtension,
              candidate.deletingLastPathComponent() == root,
              candidate.deletingLastPathComponent().resolvingSymlinksInPath()
                == root.resolvingSymlinksInPath()
        else { throw RecorderProjectLibraryError.unsafeProjectLocation }

        let values = try candidate.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
        guard values.isDirectory == true, values.isSymbolicLink != true else {
            throw RecorderProjectLibraryError.unsafeProjectLocation
        }
        let document = try await projectStore.load(from: candidate)
        guard document.manifest.projectID == project.id else {
            throw RecorderProjectLibraryError.projectIdentityMismatch
        }
        return try trashHandler(candidate)
    }

    static func moveToSystemTrash(_ url: URL) throws -> URL? {
        var resultingURL: NSURL?
        try FileManager.default.trashItem(at: url, resultingItemURL: &resultingURL)
        return resultingURL as URL?
    }
}

enum RecorderProjectLibraryError: LocalizedError {
    case unsafeProjectLocation
    case projectIdentityMismatch

    var errorDescription: String? {
        switch self {
        case .unsafeProjectLocation:
            L10n.string(
                "recorder.library.delete.unsafe",
                "Das Projekt liegt nicht direkt in der Recorder-Bibliothek und wurde deshalb nicht verändert."
            )
        case .projectIdentityMismatch:
            L10n.string(
                "recorder.library.delete.identityMismatch",
                "Die Projektidentität hat sich geändert. Aktualisiere die Bibliothek und versuche es erneut."
            )
        }
    }
}
