import Darwin
import Foundation

extension CommercialDefinitiveDenyFileSystem {
    func withStorageDirectory<Result>(
        create: Bool,
        _ body: (Int32) throws -> Result
    ) throws -> Result? {
        guard let applicationSupportURL,
              applicationSupportURL.isFileURL
        else { throw CommercialDefinitiveDenyStoreError.storageUnavailable }
        // Preserve the supplied filesystem components. Foundation may resolve
        // an existing /private/tmp path back to the /tmp symlink while
        // standardizing, which would undermine the descriptor-based no-follow
        // traversal below.
        let components = applicationSupportURL.pathComponents
        guard components.first == "/" else {
            throw CommercialDefinitiveDenyStoreError.unsafeStoragePath
        }
        let rootFD = open("/", O_RDONLY | O_CLOEXEC | O_DIRECTORY | O_NOFOLLOW)
        guard rootFD >= 0 else { throw CommercialDefinitiveDenyStoreError.storageUnavailable }
        var descriptors = [rootFD]
        defer { descriptors.reversed().forEach { _ = close($0) } }

        for component in components.dropFirst() {
            try requireSafeComponent(component)
            guard let parentFD = descriptors.last else {
                throw CommercialDefinitiveDenyStoreError.storageUnavailable
            }
            guard let descriptor = try openDirectory(
                component,
                below: parentFD,
                create: false,
                requireCurrentOwner: false
            ) else { throw CommercialDefinitiveDenyStoreError.storageUnavailable }
            descriptors.append(descriptor)
        }
        guard let supportFD = descriptors.last else {
            throw CommercialDefinitiveDenyStoreError.storageUnavailable
        }
        try requireDirectory(supportFD, ownedByCurrentUser: true)

        for component in directoryComponents {
            try requireSafeComponent(component)
            guard let parentFD = descriptors.last else {
                throw CommercialDefinitiveDenyStoreError.storageUnavailable
            }
            guard let descriptor = try openDirectory(
                component,
                below: parentFD,
                create: create,
                requireCurrentOwner: true
            ) else { return nil }
            descriptors.append(descriptor)
        }
        guard let directoryFD = descriptors.last else {
            throw CommercialDefinitiveDenyStoreError.storageUnavailable
        }
        return try body(directoryFD)
    }

    private func openDirectory(
        _ component: String,
        below parentFD: Int32,
        create: Bool,
        requireCurrentOwner: Bool
    ) throws -> Int32? {
        var descriptor = openat(
            parentFD,
            component,
            O_RDONLY | O_CLOEXEC | O_DIRECTORY | O_NOFOLLOW
        )
        if descriptor < 0, errno == ENOENT, create {
            if mkdirat(parentFD, component, mode_t(0o700)) != 0, errno != EEXIST {
                throw pathError()
            }
            try synchronizeDirectory(parentFD)
            descriptor = openat(
                parentFD,
                component,
                O_RDONLY | O_CLOEXEC | O_DIRECTORY | O_NOFOLLOW
            )
        }
        guard descriptor >= 0 else {
            if errno == ENOENT, !create { return nil }
            throw pathError()
        }
        do {
            try requireDirectory(descriptor, ownedByCurrentUser: requireCurrentOwner)
            if requireCurrentOwner {
                guard fchmod(descriptor, mode_t(0o700)) == 0 else { throw pathError() }
                try synchronizeDirectory(descriptor)
            }
            return descriptor
        } catch {
            _ = close(descriptor)
            throw error
        }
    }

    private func requireDirectory(_ descriptor: Int32, ownedByCurrentUser: Bool) throws {
        var metadata = stat()
        guard fstat(descriptor, &metadata) == 0,
              metadata.st_mode & S_IFMT == S_IFDIR,
              !ownedByCurrentUser || metadata.st_uid == geteuid()
        else { throw CommercialDefinitiveDenyStoreError.unsafeStoragePath }
    }

    private func requireSafeComponent(_ component: String) throws {
        guard !component.isEmpty,
              component != ".",
              component != "..",
              !component.contains("/"),
              !component.contains("\0")
        else { throw CommercialDefinitiveDenyStoreError.unsafeStoragePath }
    }

    private func synchronizeDirectory(_ descriptor: Int32) throws {
        while fsync(descriptor) != 0 {
            if errno == EINTR { continue }
            throw pathError()
        }
        while fcntl(descriptor, F_FULLFSYNC) != 0 {
            if errno == EINTR { continue }
            throw pathError()
        }
    }

    private func pathError() -> CommercialDefinitiveDenyStoreError {
        if errno == ELOOP || errno == ENOTDIR {
            return .unsafeStoragePath
        }
        return .persistenceFailed(errno)
    }
}
