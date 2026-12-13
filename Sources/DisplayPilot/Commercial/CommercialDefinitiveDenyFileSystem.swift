import Darwin
import Foundation

struct CommercialDefinitiveDenyFileSystem {
    let applicationSupportURL: URL?
    let directoryComponents: [String]
    let maximumTokenBytes: Int
    private let fileName: String
    private let temporaryNamePrefix: String

    init(
        applicationSupportURL: URL?,
        bundleIdentifier: String,
        maximumTokenBytes: Int,
        fileName: String = "definitive-deny-v2.jwt",
        temporaryNamePrefix: String = ".definitive-deny-"
    ) {
        self.applicationSupportURL = applicationSupportURL
        self.directoryComponents = [bundleIdentifier, "Commercial"]
        self.maximumTokenBytes = maximumTokenBytes
        self.fileName = fileName
        self.temporaryNamePrefix = temporaryNamePrefix
    }

    func token() throws -> String? {
        try withStorageDirectory(create: false) { directoryFD in
            try readToken(from: directoryFD)
        } ?? nil
    }

    func persist(token: String) throws {
        let data = Data(token.utf8)
        guard !data.isEmpty, data.count <= maximumTokenBytes else {
            throw CommercialDefinitiveDenyStoreError.invalidToken
        }
        guard try withStorageDirectory(create: true, { directoryFD in
            _ = try requireSafeFileIfPresent(in: directoryFD)
            let temporaryName = "\(temporaryNamePrefix)\(UUID().uuidString).tmp"
            let temporaryFD = openat(
                directoryFD,
                temporaryName,
                O_WRONLY | O_CREAT | O_EXCL | O_CLOEXEC | O_NOFOLLOW,
                mode_t(0o600)
            )
            guard temporaryFD >= 0 else { throw persistenceError() }
            var needsCleanup = true
            defer {
                _ = close(temporaryFD)
                if needsCleanup { _ = unlinkat(directoryFD, temporaryName, 0) }
            }
            try write(data, to: temporaryFD)
            guard fchmod(temporaryFD, mode_t(0o600)) == 0 else { throw persistenceError() }
            try synchronizeFile(temporaryFD)
            guard renameat(directoryFD, temporaryName, directoryFD, fileName) == 0 else {
                throw persistenceError()
            }
            needsCleanup = false
            try synchronizeDirectory(directoryFD)
            // F_FULLFSYNC on the still-open renamed file drains the directory
            // fsync that precedes it on the same device. This makes the rename
            // ordering durable across an OS crash or sudden power loss.
            try synchronizeFile(temporaryFD)
            guard try readToken(from: directoryFD) == token else {
                throw CommercialDefinitiveDenyStoreError.persistenceFailed(EIO)
            }
            return ()
        }) != nil else {
            throw CommercialDefinitiveDenyStoreError.storageUnavailable
        }
    }

    func removeToken() throws {
        _ = try withStorageDirectory(create: false) { directoryFD in
            guard try requireSafeFileIfPresent(in: directoryFD) else { return }
            guard unlinkat(directoryFD, fileName, 0) == 0 else {
                if errno == ENOENT { return }
                throw persistenceError()
            }
            try synchronizeDirectory(directoryFD)
        }
    }

    private func readToken(from directoryFD: Int32) throws -> String? {
        let descriptor = openat(directoryFD, fileName, O_RDONLY | O_CLOEXEC | O_NOFOLLOW)
        guard descriptor >= 0 else {
            if errno == ENOENT { return nil }
            if errno == ELOOP { throw CommercialDefinitiveDenyStoreError.unsafeStoragePath }
            throw persistenceError()
        }
        defer { _ = close(descriptor) }
        let metadata = try requireSafeFile(descriptor)
        guard metadata.st_size > 0,
              metadata.st_size <= off_t(maximumTokenBytes)
        else { throw CommercialDefinitiveDenyStoreError.invalidToken }
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: min(4_096, maximumTokenBytes + 1))
        while data.count <= maximumTokenBytes {
            let requested = min(buffer.count, maximumTokenBytes + 1 - data.count)
            let count = buffer.withUnsafeMutableBytes {
                read(descriptor, $0.baseAddress, requested)
            }
            if count < 0 {
                if errno == EINTR { continue }
                throw persistenceError()
            }
            if count == 0 { break }
            data.append(contentsOf: buffer[..<count])
        }
        guard !data.isEmpty,
              data.count <= maximumTokenBytes,
              let token = String(data: data, encoding: .utf8),
              !token.isEmpty
        else { throw CommercialDefinitiveDenyStoreError.invalidToken }
        return token
    }

    private func write(_ data: Data, to descriptor: Int32) throws {
        try data.withUnsafeBytes { bytes in
            guard let baseAddress = bytes.baseAddress else {
                throw CommercialDefinitiveDenyStoreError.invalidToken
            }
            var offset = 0
            while offset < bytes.count {
                let count = Darwin.write(
                    descriptor,
                    baseAddress.advanced(by: offset),
                    bytes.count - offset
                )
                if count < 0 {
                    if errno == EINTR { continue }
                    throw persistenceError()
                }
                guard count > 0 else {
                    throw CommercialDefinitiveDenyStoreError.persistenceFailed(EIO)
                }
                offset += count
            }
        }
    }

    private func requireSafeFileIfPresent(in directoryFD: Int32) throws -> Bool {
        var metadata = stat()
        guard fstatat(directoryFD, fileName, &metadata, AT_SYMLINK_NOFOLLOW) == 0 else {
            if errno == ENOENT { return false }
            throw persistenceError()
        }
        try requireSafeFileMetadata(metadata)
        return true
    }

    @discardableResult
    private func requireSafeFile(_ descriptor: Int32) throws -> stat {
        var metadata = stat()
        guard fstat(descriptor, &metadata) == 0 else { throw persistenceError() }
        try requireSafeFileMetadata(metadata)
        return metadata
    }

    private func requireSafeFileMetadata(_ metadata: stat) throws {
        guard metadata.st_mode & S_IFMT == S_IFREG,
              metadata.st_uid == geteuid(),
              metadata.st_nlink == 1,
              metadata.st_mode & mode_t(0o077) == 0
        else { throw CommercialDefinitiveDenyStoreError.unsafeStoragePath }
    }

    private func synchronizeFile(_ descriptor: Int32) throws {
        while fcntl(descriptor, F_FULLFSYNC) != 0 {
            if errno == EINTR { continue }
            throw persistenceError()
        }
    }

    private func synchronizeDirectory(_ descriptor: Int32) throws {
        while fsync(descriptor) != 0 {
            if errno == EINTR { continue }
            throw persistenceError()
        }
        while fcntl(descriptor, F_FULLFSYNC) != 0 {
            if errno == EINTR { continue }
            throw persistenceError()
        }
    }

    private func persistenceError() -> CommercialDefinitiveDenyStoreError {
        .persistenceFailed(errno)
    }
}
