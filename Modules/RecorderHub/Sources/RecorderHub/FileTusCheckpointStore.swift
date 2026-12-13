import Foundation

/// Stores one small, secret-free JSON document per transfer. `Data.write(.atomic)`
/// uses a same-directory temporary file and rename, so crashes expose either
/// the previous complete checkpoint or the next complete checkpoint.
public actor FileTusCheckpointStore: TusCheckpointStore {
    private static let maximumCheckpointBytes = 256 * 1_024

    private let directoryURL: URL
    private let encoder: JSONEncoder
    private let decoder: JSONDecoder

    public init(directoryURL: URL) {
        self.directoryURL = directoryURL.standardizedFileURL
        self.encoder = HubJSON.encoder()
        self.decoder = HubJSON.decoder()
    }

    public func load(transferID: UUID) async throws -> TusUploadCheckpoint? {
        let url = checkpointURL(transferID)
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        do {
            let values = try url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey])
            guard values.isRegularFile == true,
                  values.isSymbolicLink != true,
                  let size = values.fileSize,
                  (1 ... Self.maximumCheckpointBytes).contains(size)
            else { throw TusUploadError.checkpointCorrupt }
            let data = try Data(contentsOf: url, options: [.mappedIfSafe])
            let value = try decoder.decode(TusUploadCheckpoint.self, from: data)
            guard value.schemaVersion == 1, value.transferID == transferID else {
                throw TusUploadError.checkpointCorrupt
            }
            return value
        } catch let error as TusUploadError {
            throw error
        } catch {
            throw TusUploadError.checkpointCorrupt
        }
    }

    /// Returns every structurally valid checkpoint for this endpoint, newest
    /// first. Invalid JSON entries are counted instead of hiding otherwise
    /// recoverable transfers; callers can surface that degraded state without
    /// trusting or deleting the malformed files.
    public func inventory(for endpoint: HubEndpoint) async throws -> TusCheckpointInventory {
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: directoryURL.path, isDirectory: &isDirectory) else {
            return TusCheckpointInventory(checkpoints: [], invalidEntryCount: 0)
        }
        guard isDirectory.boolValue else { throw TusUploadError.checkpointCorrupt }

        do {
            let directoryValues = try directoryURL.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
            guard directoryValues.isDirectory == true, directoryValues.isSymbolicLink != true else {
                throw TusUploadError.checkpointCorrupt
            }
            let urls = try FileManager.default.contentsOfDirectory(
                at: directoryURL,
                includingPropertiesForKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey],
                options: [.skipsHiddenFiles]
            )
            var checkpoints: [TusUploadCheckpoint] = []
            var invalidEntryCount = 0
            for url in urls where url.pathExtension == "json" {
                let stem = url.deletingPathExtension().lastPathComponent
                guard let transferID = UUID(uuidString: stem),
                      url.lastPathComponent == "\(transferID.uuidString.lowercased()).json"
                else {
                    invalidEntryCount += 1
                    continue
                }
                do {
                    guard let checkpoint = try await load(transferID: transferID) else {
                        invalidEntryCount += 1
                        continue
                    }
                    checkpoints.append(try checkpoint.validated(for: endpoint, transferID: transferID))
                } catch {
                    invalidEntryCount += 1
                }
            }
            checkpoints.sort {
                if $0.updatedAt != $1.updatedAt { return $0.updatedAt > $1.updatedAt }
                return $0.transferID.uuidString < $1.transferID.uuidString
            }
            return TusCheckpointInventory(
                checkpoints: checkpoints,
                invalidEntryCount: invalidEntryCount
            )
        } catch let error as TusUploadError {
            throw error
        } catch {
            throw TusUploadError.checkpointCorrupt
        }
    }

    public func save(_ checkpoint: TusUploadCheckpoint) async throws {
        do {
            guard checkpoint.schemaVersion == 1 else { throw TusUploadError.checkpointCorrupt }
            let data = try encoder.encode(checkpoint)
            guard (1 ... Self.maximumCheckpointBytes).contains(data.count) else {
                throw TusUploadError.checkpointCorrupt
            }
            try ensureDirectory()
            let url = checkpointURL(checkpoint.transferID)
            if itemExistsIncludingSymbolicLink(at: url) {
                try requireRegularFile(url)
            }
            // Foundation's iOS-style file-protection options can either fail
            // the same-directory temporary write or make the replacement
            // unreadable to the creating process on macOS. This document is
            // deliberately secret-free; macOS isolation is provided by the
            // owner-only directory and file modes below while `.atomic`
            // preserves the crash-consistent replacement contract.
            try data.write(to: url, options: [.atomic])
            try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
        } catch let error as TusUploadError {
            throw error
        } catch {
            throw TusUploadError.checkpointCorrupt
        }
    }

    public func remove(transferID: UUID) async throws {
        do {
            let url = checkpointURL(transferID)
            guard itemExistsIncludingSymbolicLink(at: url) else { return }
            try requireRegularFile(url)
            try FileManager.default.removeItem(at: url)
        } catch let error as TusUploadError {
            throw error
        } catch {
            throw TusUploadError.checkpointCorrupt
        }
    }

    private func checkpointURL(_ transferID: UUID) -> URL {
        directoryURL.appendingPathComponent("\(transferID.uuidString.lowercased()).json", isDirectory: false)
    }

    private func ensureDirectory() throws {
        if itemExistsIncludingSymbolicLink(at: directoryURL) {
            let values = try directoryURL.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
            guard values.isDirectory == true, values.isSymbolicLink != true else {
                throw TusUploadError.checkpointCorrupt
            }
        } else {
            try FileManager.default.createDirectory(
                at: directoryURL,
                withIntermediateDirectories: true,
                attributes: [.posixPermissions: 0o700]
            )
        }
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: directoryURL.path)
    }

    private func requireRegularFile(_ url: URL) throws {
        let values = try url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
        guard values.isRegularFile == true, values.isSymbolicLink != true else {
            throw TusUploadError.checkpointCorrupt
        }
    }

    private func itemExistsIncludingSymbolicLink(at url: URL) -> Bool {
        FileManager.default.fileExists(atPath: url.path)
            || (try? FileManager.default.destinationOfSymbolicLink(atPath: url.path)) != nil
    }
}
