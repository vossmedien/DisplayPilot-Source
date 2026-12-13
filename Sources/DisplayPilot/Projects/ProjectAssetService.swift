import CryptoKit
import Foundation

private struct ProjectAssetPlan {
    var sourceURL: URL
    var destinationURL: URL
    var sourceByteCount: Int64
    var sourceKind: ProjectAssetSourceKind
    var outputFormat: ProjectAssetOutputFormat
    var imagePixelSize: ProjectAssetPixelSize?
}
actor ProjectAssetService {
    private let fileManager = FileManager.default
    private let imageEncoder = ProjectAssetImageEncoder()
    private let limits: ProjectAssetLimits
    private var issuedReceipts = [String: ProjectAssetReceipt]()

    init(limits: ProjectAssetLimits = .default) {
        self.limits = ProjectAssetLimits(
            maximumOriginalBytes: min(max(limits.maximumOriginalBytes, 1), ProjectAssetLimits.default.maximumOriginalBytes),
            maximumWebInputBytes: min(max(limits.maximumWebInputBytes, 1), ProjectAssetLimits.default.maximumWebInputBytes),
            maximumWebPixels: min(max(limits.maximumWebPixels, 1), ProjectAssetLimits.default.maximumWebPixels),
            maximumWebOutputBytes: min(max(limits.maximumWebOutputBytes, 1), ProjectAssetLimits.default.maximumWebOutputBytes)
        )
    }

    func preview(_ request: ProjectAssetRequest) throws -> ProjectAssetPreview {
        let source = request.sourceURL.standardizedFileURL
        let destination = request.destinationDirectory.standardizedFileURL
        return try withSecurityScope(source) {
            try withSecurityScope(destination) {
                let plan = try makePlan(request, source: source, destination: destination)
                return ProjectAssetPreview(
                    sourceURL: plan.sourceURL,
                    sourceByteCount: plan.sourceByteCount,
                    sourceKind: plan.sourceKind,
                    recipe: request.recipe,
                    targetURL: plan.destinationURL,
                    destinationState: destinationState(destination, target: plan.destinationURL),
                    imagePixelSize: plan.imagePixelSize,
                    outputFormat: plan.outputFormat
                )
            }
        }
    }

    func create(_ request: ProjectAssetRequest) throws -> ProjectAssetReceipt {
        let source = request.sourceURL.standardizedFileURL
        let destination = request.destinationDirectory.standardizedFileURL
        let receipt = try withSecurityScope(source) {
            try withSecurityScope(destination) {
                let plan = try makePlan(request, source: source, destination: destination)
                try requireSafeDirectory(destination)
                guard !fileManager.fileExists(atPath: plan.destinationURL.path) else {
                    throw ProjectAssetError.nameConflict(plan.destinationURL)
                }
                let staging = destination.appendingPathComponent(".displaypilot-asset-\(UUID().uuidString)")
                defer { try? fileManager.removeItem(at: staging) }
                switch request.recipe {
                case .originalCopy, .projectShare:
                    if plan.outputFormat == .original {
                        try Self.snapshotProviderInput(from: source, to: staging, maximumByteCount: limits.maximumOriginalBytes)
                    } else {
                        let encoded = try imageEncoder.encode(sourceURL: source, options: .projectShare, limits: limits)
                        guard encoded.format == plan.outputFormat else { throw ProjectAssetError.sourceUnavailable }
                        try encoded.data.write(to: staging, options: [.atomic])
                    }
                case .webImage(let options):
                    let encoded = try imageEncoder.encode(sourceURL: source, options: options, limits: limits)
                    guard encoded.format == plan.outputFormat else { throw ProjectAssetError.sourceUnavailable }
                    try encoded.data.write(to: staging, options: [.atomic])
                }
                let fingerprint = try fingerprint(of: staging, maximumByteCount: outputLimit(for: request.recipe))
                try checkCancellation()
                try fileManager.moveItem(at: staging, to: plan.destinationURL)
                return ProjectAssetReceipt(
                    outputURL: plan.destinationURL,
                    byteCount: fingerprint.byteCount,
                    sha256: fingerprint.sha256,
                    inode: fingerprint.inode
                )
            }
        }
        issuedReceipts[receipt.id] = receipt
        return receipt
    }

    func undo(_ receipt: ProjectAssetReceipt) throws {
        guard receipt.version == 1, issuedReceipts[receipt.id] == receipt else {
            throw ProjectAssetError.undoUnavailable
        }
        let output = receipt.outputURL.standardizedFileURL
        let parent = output.deletingLastPathComponent()
        try withSecurityScope(parent) {
            try requireSafeDirectory(parent)
            try verifyUnchanged(output, receipt: receipt)
            let quarantine = parent.appendingPathComponent(".displaypilot-asset-undo-\(receipt.id)")
            guard !fileManager.fileExists(atPath: quarantine.path) else { throw ProjectAssetError.undoUnavailable }
            try fileManager.moveItem(at: output, to: quarantine)
            do {
                try verifyUnchanged(quarantine, receipt: receipt)
                try fileManager.removeItem(at: quarantine)
                issuedReceipts[receipt.id] = nil
            } catch {
                if !fileManager.fileExists(atPath: output.path) {
                    try? fileManager.moveItem(at: quarantine, to: output)
                }
                throw error
            }
        }
    }

    private func makePlan(_ request: ProjectAssetRequest, source: URL, destination: URL) throws -> ProjectAssetPlan {
        let sourceByteCount = try requireSafeSource(source)
        let imageInfo: ProjectAssetImageInspection?
        let format: ProjectAssetOutputFormat
        let extensionName: String
        switch request.recipe {
        case .originalCopy:
            guard sourceByteCount <= limits.maximumOriginalBytes else { throw ProjectAssetError.inputTooLarge }
            imageInfo = try? imageEncoder.inspect(url: source, limits: limits)
            format = .original
            extensionName = ProjectAssetFilename.safeExtension(source.pathExtension)
        case .projectShare:
            guard sourceByteCount <= limits.maximumOriginalBytes else { throw ProjectAssetError.inputTooLarge }
            if imageEncoder.recognizes(url: source) {
                guard sourceByteCount <= limits.maximumWebInputBytes else { throw ProjectAssetError.inputTooLarge }
                let inspection = try imageEncoder.inspect(url: source, limits: limits)
                imageInfo = inspection
                format = try imageEncoder.outputFormat(for: .projectShare, inspection: inspection)
                extensionName = format == .png ? "png" : "jpg"
            } else {
                imageInfo = nil
                format = .original
                extensionName = ProjectAssetFilename.safeExtension(source.pathExtension)
            }
        case .webImage(let options):
            guard sourceByteCount <= limits.maximumWebInputBytes else { throw ProjectAssetError.inputTooLarge }
            let inspection = try imageEncoder.inspect(url: source, limits: limits)
            imageInfo = inspection
            format = try imageEncoder.outputFormat(for: options, inspection: inspection)
            extensionName = format == .png ? "png" : "jpg"
        }
        let name = try ProjectAssetFilename.make(request.requestedName, sourceExtension: source.pathExtension, outputExtension: extensionName)
        let target = destination.appendingPathComponent(name)
        guard target.deletingLastPathComponent().path == destination.path else { throw ProjectAssetError.invalidName }
        return ProjectAssetPlan(
            sourceURL: source,
            destinationURL: target,
            sourceByteCount: sourceByteCount,
            sourceKind: imageInfo == nil ? .file : .image,
            outputFormat: format,
            imagePixelSize: imageInfo?.pixelSize
        )
    }

    private func requireSafeSource(_ url: URL) throws -> Int64 {
        let values = try url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey])
        guard values.isRegularFile == true else { throw ProjectAssetError.sourceUnavailable }
        guard values.isSymbolicLink != true else { throw ProjectAssetError.sourceIsSymlink }
        guard let size = values.fileSize, size >= 0 else { throw ProjectAssetError.sourceUnavailable }
        return Int64(size)
    }

    private func requireSafeDirectory(_ url: URL) throws {
        let values = try url.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
        guard values.isDirectory == true else { throw ProjectAssetError.destinationUnavailable }
        guard values.isSymbolicLink != true else { throw ProjectAssetError.destinationIsSymlink }
    }

    private func fingerprint(of url: URL, maximumByteCount: Int64) throws -> (byteCount: Int64, sha256: String, inode: UInt64?) {
        let values = try url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey])
        guard values.isRegularFile == true, values.isSymbolicLink != true,
              let expectedSize = values.fileSize else { throw ProjectAssetError.undoRefusedBecauseChanged }
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        var digest = SHA256()
        var byteCount: Int64 = 0
        while let data = try handle.read(upToCount: 1_048_576), !data.isEmpty {
            try checkCancellation()
            digest.update(data: data)
            byteCount += Int64(data.count)
            guard byteCount <= maximumByteCount else { throw ProjectAssetError.inputTooLarge }
        }
        guard byteCount == Int64(expectedSize) else { throw ProjectAssetError.undoRefusedBecauseChanged }
        let hash = digest.finalize().map { String(format: "%02x", $0) }.joined()
        let inode = (try? fileManager.attributesOfItem(atPath: url.path)[.systemFileNumber] as? NSNumber)?.uint64Value
        return (byteCount, hash, inode)
    }

    private func verifyUnchanged(_ url: URL, receipt: ProjectAssetReceipt) throws {
        guard fileManager.fileExists(atPath: url.path) else { throw ProjectAssetError.undoUnavailable }
        do {
            let current = try fingerprint(of: url, maximumByteCount: limits.maximumOriginalBytes)
            guard current.byteCount == receipt.byteCount, current.sha256 == receipt.sha256,
                  current.inode == receipt.inode else { throw ProjectAssetError.undoRefusedBecauseChanged }
        } catch let error as ProjectAssetError {
            throw error == .cancelled ? error : ProjectAssetError.undoRefusedBecauseChanged
        }
    }

    private func destinationState(_ directory: URL, target: URL) -> ProjectAssetDestinationState {
        guard (try? requireSafeDirectory(directory)) != nil else { return .inaccessible }
        return fileManager.fileExists(atPath: target.path) ? .nameConflict : .available
    }

    private func outputLimit(for recipe: ProjectAssetRecipe) -> Int64 {
        switch recipe {
        case .webImage: Int64(limits.maximumWebOutputBytes)
        case .originalCopy, .projectShare: limits.maximumOriginalBytes
        }
    }

    private func withSecurityScope<T>(_ url: URL, _ body: () throws -> T) throws -> T {
        let didAccess = url.startAccessingSecurityScopedResource()
        defer { if didAccess { url.stopAccessingSecurityScopedResource() } }
        return try body()
    }

    private func checkCancellation() throws {
        guard !Task.isCancelled else { throw ProjectAssetError.cancelled }
    }
}
