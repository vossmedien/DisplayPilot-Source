import CryptoKit
import Foundation

actor ProjectTemplateService {
    private let fileManager = FileManager.default
    private var issuedReceipts = [String: ProjectTemplateCreationReceipt]()

    func preview(_ request: ProjectTemplateRequest) throws -> ProjectTemplatePreview {
        let entries = try ProjectTemplateRenderer.render(request)
        let projectName = try ProjectTemplateRenderer.safeProjectName(request.values.projectName)
        let destination = request.destinationDirectory.standardizedFileURL
        let target = destination.appendingPathComponent(projectName, isDirectory: true)
        return try withSecurityScope(destination) {
            ProjectTemplatePreview(
                projectName: projectName,
                destinationDirectory: destination,
                targetURL: target,
                entries: entries.map(previewEntry),
                destinationState: destinationState(destination, target: target)
            )
        }
    }
    func create(_ request: ProjectTemplateRequest) throws -> ProjectTemplateCreationReceipt {
        let entries = try ProjectTemplateRenderer.render(request)
        let projectName = try ProjectTemplateRenderer.safeProjectName(request.values.projectName)
        let destination = request.destinationDirectory.standardizedFileURL
        let receipt = try withSecurityScope(destination) {
            try requireSafeDirectory(destination)
            let target = destination.appendingPathComponent(projectName, isDirectory: true)
            guard target.deletingLastPathComponent().path == destination.path else {
                throw ProjectTemplateError.unsafePath(projectName)
            }
            guard !fileManager.fileExists(atPath: target.path) else {
                throw ProjectTemplateError.nameConflict(target)
            }
            let staging = destination.appendingPathComponent(".displaypilot-template-\(UUID().uuidString)", isDirectory: true)
            defer { try? fileManager.removeItem(at: staging) }
            try fileManager.createDirectory(at: staging, withIntermediateDirectories: false)
            try materialize(entries, in: staging)
            let manifest = try manifest(for: staging)
            try checkCancellation()
            try fileManager.moveItem(at: staging, to: target)
            return ProjectTemplateCreationReceipt(createdRootURL: target, manifest: manifest)
        }
        issuedReceipts[receipt.id] = receipt
        return receipt
    }
    func undo(_ receipt: ProjectTemplateCreationReceipt) throws {
        guard receipt.version == 1, issuedReceipts[receipt.id] == receipt else {
            throw ProjectTemplateError.undoUnavailable
        }
        let root = receipt.createdRootURL.standardizedFileURL
        let parent = root.deletingLastPathComponent()
        try withSecurityScope(parent) {
            try requireSafeDirectory(parent)
            try verifyUnchanged(root, receipt: receipt)
            let quarantine = parent.appendingPathComponent(".displaypilot-undo-\(receipt.id)", isDirectory: true)
            guard !fileManager.fileExists(atPath: quarantine.path) else { throw ProjectTemplateError.undoUnavailable }
            try fileManager.moveItem(at: root, to: quarantine)
            do {
                try verifyUnchanged(quarantine, receipt: receipt)
                try fileManager.removeItem(at: quarantine)
                issuedReceipts[receipt.id] = nil
            } catch {
                if !fileManager.fileExists(atPath: root.path) {
                    try? fileManager.moveItem(at: quarantine, to: root)
                }
                throw error
            }
        }
    }

    func importStructure(from sourceDirectory: URL, title: String, summary: String = "Importierte lokale Projektstruktur.", policy: ProjectTemplateStructureImportPolicy = .boundedDefault) throws -> ProjectTemplateDefinition {
        guard policy.maximumDepth > 0, policy.maximumEntries > 0, policy.maximumTextFileBytes > 0 else { throw ProjectTemplateError.invalidTemplate }
        let policy = ProjectTemplateStructureImportPolicy(maximumDepth: min(policy.maximumDepth, 8), maximumEntries: min(policy.maximumEntries, 120), maximumTextFileBytes: min(policy.maximumTextFileBytes, 128 * 1_024))
        let cleanedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanedTitle.isEmpty, cleanedTitle.count <= 120 else { throw ProjectTemplateError.invalidTemplate }
        let source = sourceDirectory.standardizedFileURL
        return try withSecurityScope(source) {
            try requireSafeDirectory(source)
            var directories = [String]()
            var files = [ProjectTemplateTextFile]()
            var count = 0
            try importEntries(from: source, policy: policy, count: &count, directories: &directories, files: &files)
            return ProjectTemplateDefinition(title: cleanedTitle, summary: String(summary.prefix(280)), directories: directories.sorted(), textFiles: files.sorted { $0.path < $1.path })
        }
    }
    private func materialize(_ entries: [ProjectTemplateRenderedEntry], in root: URL) throws {
        for entry in entries {
            try checkCancellation()
            let url = try childURL(root: root, relativePath: entry.relativePath)
            switch entry.kind {
            case .directory:
                try fileManager.createDirectory(at: url, withIntermediateDirectories: false)
            case .textFile(let contents):
                guard let data = contents.data(using: .utf8) else { throw ProjectTemplateError.invalidTemplate }
                try data.write(to: url, options: [.atomic])
            }
        }
    }
    private func importEntries(
        from directory: URL,
        policy: ProjectTemplateStructureImportPolicy,
        count: inout Int,
        directories: inout [String],
        files: inout [ProjectTemplateTextFile]
    ) throws {
        guard let entries = fileManager.enumerator(
            at: directory,
            includingPropertiesForKeys: [.isDirectoryKey, .isRegularFileKey, .isSymbolicLinkKey],
            options: [.skipsHiddenFiles, .skipsPackageDescendants]
        ) else { throw ProjectTemplateError.invalidTemplate }
        let rootPath = directory.path.hasSuffix("/") ? directory.path : directory.path + "/"
        while let child = entries.nextObject() as? URL {
            try checkCancellation()
            count += 1
            guard count <= policy.maximumEntries else { throw ProjectTemplateError.importLimitExceeded }
            let path = child.standardizedFileURL.path
            guard path.hasPrefix(rootPath) else { throw ProjectTemplateError.unsafePath(path) }
            let relativePath = String(path.dropFirst(rootPath.count))
            guard let safePath = try? ProjectTemplateRenderer.safeRelativePath(relativePath),
                  safePath.split(separator: "/").count <= policy.maximumDepth else {
                throw ProjectTemplateError.importLimitExceeded
            }
            let values = try child.resourceValues(forKeys: [.isDirectoryKey, .isRegularFileKey, .isSymbolicLinkKey])
            if values.isSymbolicLink == true { throw ProjectTemplateError.symlinkDetected(relativePath) }
            if values.isDirectory == true {
                directories.append(relativePath)
            } else if values.isRegularFile == true {
                guard supportedTextExtensions.contains(child.pathExtension.lowercased()) ||
                        supportedTextFileNames.contains(child.lastPathComponent.lowercased()) else {
                    throw ProjectTemplateError.unsupportedImportedFile(relativePath)
                }
                let data: Data
                do {
                    data = try ProjectTemplateBoundedFileReader.read(from: child, maximumByteCount: policy.maximumTextFileBytes)
                } catch {
                    throw ProjectTemplateError.unsupportedImportedFile(relativePath)
                }
                guard data.count <= policy.maximumTextFileBytes, let text = String(data: data, encoding: .utf8) else {
                    throw ProjectTemplateError.unsupportedImportedFile(relativePath)
                }
                files.append(ProjectTemplateTextFile(path: relativePath, contents: text, substitutesProjectValues: false))
            } else {
                throw ProjectTemplateError.unsupportedImportedFile(relativePath)
            }
        }
    }
    private func manifest(for root: URL) throws -> [ProjectTemplateManifestEntry] {
        var entries = [ProjectTemplateManifestEntry]()
        try appendManifest(of: root, relativePath: "", to: &entries)
        return entries.sorted { $0.relativePath < $1.relativePath }
    }
    private func appendManifest(of url: URL, relativePath: String, to entries: inout [ProjectTemplateManifestEntry]) throws {
        let values = try url.resourceValues(forKeys: [.isDirectoryKey, .isRegularFileKey, .isSymbolicLinkKey])
        if values.isSymbolicLink == true { throw ProjectTemplateError.symlinkDetected(relativePath) }
        if values.isDirectory == true {
            entries.append(manifestEntry(path: relativePath, kind: .directory, data: nil, url: url))
            let children = try fileManager.contentsOfDirectory(at: url, includingPropertiesForKeys: nil, options: [])
            for child in children.sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) {
                let path = relativePath.isEmpty ? child.lastPathComponent : "\(relativePath)/\(child.lastPathComponent)"
                try appendManifest(of: child, relativePath: path, to: &entries)
            }
        } else if values.isRegularFile == true {
            try appendManifestFile(url, relativePath: relativePath, to: &entries)
        } else {
            throw ProjectTemplateError.undoRefusedBecauseChanged(relativePath)
        }
    }
    private func appendManifestFile(_ url: URL, relativePath: String, to entries: inout [ProjectTemplateManifestEntry]) throws {
        let data = try ProjectTemplateBoundedFileReader.read(from: url, maximumByteCount: 1_024 * 1_024)
        entries.append(manifestEntry(path: relativePath, kind: .textFile, data: data, url: url))
    }

    private func manifestEntry(path: String, kind: ProjectTemplateManifestEntry.Kind, data: Data?, url: URL) -> ProjectTemplateManifestEntry {
        let inode = (try? fileManager.attributesOfItem(atPath: url.path)[.systemFileNumber] as? NSNumber)?.uint64Value
        let hash = data.map { SHA256.hash(data: $0).map { String(format: "%02x", $0) }.joined() }
        return ProjectTemplateManifestEntry(relativePath: path, kind: kind, byteCount: data?.count ?? 0, sha256: hash, inode: inode)
    }

    private func verifyUnchanged(_ root: URL, receipt: ProjectTemplateCreationReceipt) throws {
        do {
            try ProjectTemplateTreeIntegrity(fileManager: fileManager).verify(root: root, receipt: receipt)
        } catch let error as ProjectTemplateError {
            throw error == .cancelled ? error : ProjectTemplateError.undoRefusedBecauseChanged(root.path)
        }
    }

    private func childURL(root: URL, relativePath: String) throws -> URL {
        let safePath = try ProjectTemplateRenderer.safeRelativePath(relativePath)
        let url = safePath.split(separator: "/").reduce(root) { $0.appendingPathComponent(String($1), isDirectory: false) }
        guard url.deletingLastPathComponent().path.hasPrefix(root.path) else { throw ProjectTemplateError.unsafePath(relativePath) }
        return url
    }

    private func requireSafeDirectory(_ url: URL) throws {
        let values = try url.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
        guard values.isDirectory == true else { throw ProjectTemplateError.destinationUnavailable }
        guard values.isSymbolicLink != true else { throw ProjectTemplateError.destinationIsSymlink }
    }

    private func destinationState(_ directory: URL, target: URL) -> ProjectTemplateDestinationState {
        guard (try? requireSafeDirectory(directory)) != nil else { return .inaccessible }
        return fileManager.fileExists(atPath: target.path) ? .nameConflict : .available
    }

    private func previewEntry(_ entry: ProjectTemplateRenderedEntry) -> ProjectTemplatePreviewEntry {
        switch entry.kind {
        case .directory: ProjectTemplatePreviewEntry(relativePath: entry.relativePath, kind: .directory, textContents: nil)
        case .textFile(let contents): ProjectTemplatePreviewEntry(relativePath: entry.relativePath, kind: .textFile, textContents: contents)
        }
    }

    private func withSecurityScope<T>(_ url: URL, _ body: () throws -> T) throws -> T {
        let didAccess = url.startAccessingSecurityScopedResource()
        defer { if didAccess { url.stopAccessingSecurityScopedResource() } }
        return try body()
    }

    private func checkCancellation() throws {
        guard !Task.isCancelled else { throw ProjectTemplateError.cancelled }
    }
    private let supportedTextExtensions: Set<String> = ["css", "html", "js", "json", "md", "svg", "swift", "text", "ts", "txt", "xml", "yaml", "yml"]
    private let supportedTextFileNames: Set<String> = ["license", "readme"]
}
