import Darwin
import DisplayPilotPowerIPC
import Foundation

struct PowerRecoveryRecord: Codable {
    var version = 1
    let sessionID: UUID
    let ownerUID: uid_t
    var changes: [PowerSettingChange]

    var isValid: Bool {
        version == 1 && ownerUID >= 501 && changes.count <= 3 && !changes.isEmpty &&
            Set(changes.map(\.setting)).count == changes.count && changes.allSatisfy {
                $0.setting.accepts($0.previous) && $0.applied == 1 && $0.previous != $0.applied &&
                    ($0.setting != .sleepDisabled || $0.previous == 0)
            }
    }
}

/// One root-owned journal and lock for all flavors: the energy settings are system-wide too.
final class PowerRecoveryJournal {
    private let directoryFD: Int32
    private let lockFD: Int32
    private static let directory = "/private/var/db/de.vossmedien.DisplayPilot.power"
    private static let recordName = "session.json"

    init() throws {
        guard geteuid() == 0 else { throw PowerHelperFailure.journalUnavailable }
        if mkdir(Self.directory, 0o700) != 0 && errno != EEXIST { throw PowerHelperFailure.journalUnavailable }
        let directory = open(Self.directory, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        guard directory >= 0 else { throw PowerHelperFailure.journalUnavailable }
        var info = stat()
        guard fstat(directory, &info) == 0, info.st_uid == 0, info.st_mode & 0o077 == 0 else {
            close(directory)
            throw PowerHelperFailure.journalUnavailable
        }
        let lock = openat(directory, "owner.lock", O_RDWR | O_CREAT | O_NOFOLLOW | O_CLOEXEC, 0o600)
        guard lock >= 0 else {
            close(directory)
            throw PowerHelperFailure.journalUnavailable
        }
        guard Self.isPrivateRegularFile(lock), flock(lock, LOCK_EX | LOCK_NB) == 0 else {
            close(lock)
            close(directory)
            throw PowerHelperFailure.alreadyManaged
        }
        directoryFD = directory
        lockFD = lock
    }

    deinit {
        close(lockFD)
        close(directoryFD)
    }

    func read() throws -> PowerRecoveryRecord? {
        let fd = openat(directoryFD, Self.recordName, O_RDONLY | O_NOFOLLOW | O_CLOEXEC)
        if fd < 0, errno == ENOENT { return nil }
        guard fd >= 0 else { throw PowerHelperFailure.journalUnavailable }
        defer { close(fd) }
        guard Self.isPrivateRegularFile(fd) else { throw PowerHelperFailure.journalUnavailable }
        var info = stat()
        guard fstat(fd, &info) == 0, (1...16_384).contains(info.st_size) else {
            throw PowerHelperFailure.journalUnavailable
        }
        let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: false)
        guard let data = try handle.read(upToCount: 16_385), data.count == info.st_size,
              let record = try? JSONDecoder().decode(PowerRecoveryRecord.self, from: data), record.isValid
        else { throw PowerHelperFailure.journalUnavailable }
        return record
    }

    func write(_ record: PowerRecoveryRecord) throws {
        guard record.isValid else { throw PowerHelperFailure.journalUnavailable }
        let data = try JSONEncoder().encode(record)
        let temporary = "session.new"
        _ = unlinkat(directoryFD, temporary, 0)
        let fd = openat(directoryFD, temporary, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, 0o600)
        guard fd >= 0 else { throw PowerHelperFailure.journalUnavailable }
        defer { close(fd); _ = unlinkat(directoryFD, temporary, 0) }
        try data.withUnsafeBytes { buffer in
            guard let base = buffer.baseAddress else { throw PowerHelperFailure.journalUnavailable }
            var offset = 0
            while offset < buffer.count {
                let written = Darwin.write(fd, base.advanced(by: offset), buffer.count - offset)
                if written < 0 && errno == EINTR { continue }
                guard written > 0 else { throw PowerHelperFailure.journalUnavailable }
                offset += written
            }
        }
        guard fsync(fd) == 0,
              renameat(directoryFD, temporary, directoryFD, Self.recordName) == 0,
              fsync(directoryFD) == 0
        else { throw PowerHelperFailure.journalUnavailable }
    }

    func clear() throws {
        guard unlinkat(directoryFD, Self.recordName, 0) == 0 || errno == ENOENT,
              fsync(directoryFD) == 0
        else { throw PowerHelperFailure.journalUnavailable }
    }

    private static func isPrivateRegularFile(_ fd: Int32) -> Bool {
        var info = stat()
        return fstat(fd, &info) == 0 && info.st_uid == 0 && info.st_nlink == 1 &&
            (info.st_mode & S_IFMT) == S_IFREG && info.st_mode & 0o077 == 0
    }
}
