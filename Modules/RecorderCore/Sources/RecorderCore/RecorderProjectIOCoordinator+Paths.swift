import Foundation

extension RecorderProjectIOCoordinator {
    func validateBundleURL(
        _ url: URL,
        fileManager: FileManager,
        mustExist: Bool
    ) throws {
        guard url.pathExtension.lowercased() == RecorderProjectLayout.bundleExtension else {
            throw RecorderCoreError.invalidProjectPath(url.path)
        }
        guard fileManager.fileExists(atPath: url.path) else {
            if mustExist { throw RecorderCoreError.invalidProjectPath(url.path) }
            return
        }
        let values = try url.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
        guard values.isDirectory == true, values.isSymbolicLink != true else {
            throw RecorderCoreError.invalidProjectPath(url.path)
        }
    }

    func ensureBundleDirectory(_ url: URL, fileManager: FileManager) throws {
        if !fileManager.fileExists(atPath: url.path) {
            try fileManager.createDirectory(at: url, withIntermediateDirectories: true)
        }
        try validateBundleURL(url, fileManager: fileManager, mustExist: true)
    }

    func ensureDirectory(
        path: String,
        below root: URL,
        fileManager: FileManager
    ) throws {
        try PackagePathPolicy.validate(path)
        let rootValues = try root.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
        guard rootValues.isDirectory == true, rootValues.isSymbolicLink != true else {
            throw RecorderCoreError.invalidProjectPath(root.path)
        }
        var current = root.standardizedFileURL
        for component in path.split(separator: "/") {
            current.appendPathComponent(String(component), isDirectory: true)
            if fileManager.fileExists(atPath: current.path) {
                let values = try current.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
                guard values.isDirectory == true, values.isSymbolicLink != true else {
                    throw RecorderCoreError.invalidProjectPath(path)
                }
            } else {
                try fileManager.createDirectory(at: current, withIntermediateDirectories: false)
            }
        }
    }

    func directoryExists(
        path: String,
        below root: URL,
        fileManager: FileManager
    ) throws -> Bool {
        try PackagePathPolicy.validate(path)
        let rootValues = try root.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
        guard rootValues.isDirectory == true, rootValues.isSymbolicLink != true else {
            throw RecorderCoreError.invalidProjectPath(root.path)
        }
        var url = root.standardizedFileURL
        for component in path.split(separator: "/") {
            url.appendPathComponent(String(component), isDirectory: true)
            guard fileManager.fileExists(atPath: url.path) else { return false }
            let values = try url.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
            guard values.isDirectory == true, values.isSymbolicLink != true else {
                throw RecorderCoreError.invalidProjectPath(path)
            }
        }
        return true
    }

    func regularFileExists(
        path: String,
        below root: URL,
        fileManager: FileManager
    ) throws -> Bool {
        let url = try PackagePathPolicy.resolvedURL(for: path, below: root)
        let parentPath = path.split(separator: "/").dropLast().joined(separator: "/")
        if !parentPath.isEmpty,
           try !directoryExists(path: parentPath, below: root, fileManager: fileManager) {
            return false
        }
        guard fileManager.fileExists(atPath: url.path) else { return false }
        let values = try url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
        guard values.isRegularFile == true, values.isSymbolicLink != true else {
            throw RecorderCoreError.invalidProjectPath(path)
        }
        return true
    }

    func safeFileURL(
        path: String,
        below root: URL,
        fileManager: FileManager
    ) throws -> URL {
        let url = try PackagePathPolicy.resolvedURL(for: path, below: root)
        let rootValues = try root.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
        guard rootValues.isDirectory == true, rootValues.isSymbolicLink != true else {
            throw RecorderCoreError.invalidProjectPath(root.path)
        }
        var parent = root.standardizedFileURL
        for component in path.split(separator: "/").dropLast() {
            parent.appendPathComponent(String(component), isDirectory: true)
            let values = try parent.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
            guard values.isDirectory == true, values.isSymbolicLink != true else {
                throw RecorderCoreError.invalidProjectPath(path)
            }
        }
        if fileManager.fileExists(atPath: url.path) {
            let values = try url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
            guard values.isRegularFile == true, values.isSymbolicLink != true else {
                throw RecorderCoreError.invalidProjectPath(path)
            }
        }
        return url
    }
}
