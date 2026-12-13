import Darwin
import Foundation

/// Holds a per-user advisory lock for the lifetime of the GUI application.
/// `LSMultipleInstancesProhibited` covers normal LaunchServices launches; this
/// lock also covers direct executable launches and multiple app-bundle copies.
final class ApplicationInstanceLock {
    private let lockFileURL: URL
    private var fileDescriptor: Int32 = -1

    private(set) var isAcquired = false

    init(lockFileURL: URL? = nil, isolationDirectory: URL? = nil) {
        self.lockFileURL = lockFileURL
            ?? isolationDirectory?.appendingPathComponent("gui-instance.lock", isDirectory: false)
            ?? Self.defaultLockFileURL()
    }

    deinit {
        release()
    }

    func acquire() -> Bool {
        guard !isAcquired else { return true }

        let directory = lockFileURL.deletingLastPathComponent()
        do {
            try FileManager.default.createDirectory(
                at: directory,
                withIntermediateDirectories: true,
                attributes: [.posixPermissions: 0o700]
            )
        } catch {
            return false
        }

        let descriptor = lockFileURL.path.withCString {
            Darwin.open(
                $0,
                O_CREAT | O_RDWR | O_CLOEXEC | O_EXLOCK | O_NONBLOCK,
                S_IRUSR | S_IWUSR
            )
        }
        guard descriptor >= 0 else { return false }

        fileDescriptor = descriptor
        isAcquired = true
        return true
    }

    func release() {
        guard fileDescriptor >= 0 else { return }
        Darwin.close(fileDescriptor)
        fileDescriptor = -1
        isAcquired = false
    }

    private static func defaultLockFileURL() -> URL {
        let applicationSupport = FileManager.default.urls(
            for: .applicationSupportDirectory,
            in: .userDomainMask
        ).first ?? FileManager.default.temporaryDirectory
        let identifier = Bundle.main.bundleIdentifier ?? "de.vossmedien.DisplayPilot"
        return applicationSupport
            .appendingPathComponent(identifier, isDirectory: true)
            .appendingPathComponent("gui-instance.lock", isDirectory: false)
    }
}
