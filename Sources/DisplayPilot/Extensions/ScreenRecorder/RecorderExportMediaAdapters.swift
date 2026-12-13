@preconcurrency import AVFoundation
import CoreGraphics
import Foundation
import ImageIO
import RecorderExport
import UniformTypeIdentifiers

struct RecorderAVThumbnailGenerator: DPVideoThumbnailGenerating {
    func writeJPEGThumbnail(
        videoURL: URL,
        timestampMs: Int64,
        destinationURL: URL,
        cancellation: any ExportCancellationChecking
    ) async throws {
        try cancellation.checkCancellation()
        let asset = AVURLAsset(url: videoURL)
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 1_920, height: 1_080)
        generator.requestedTimeToleranceBefore = CMTime(value: 100, timescale: 1_000)
        generator.requestedTimeToleranceAfter = CMTime(value: 100, timescale: 1_000)
        let image: CGImage
        do {
            image = try await generator.image(at: CMTime(value: timestampMs, timescale: 1_000)).image
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            if Task.isCancelled {
                throw CancellationError()
            }
            throw RecorderExportAdapterError.thumbnailFailed
        }
        try cancellation.checkCancellation()
        guard let destination = CGImageDestinationCreateWithURL(
            destinationURL as CFURL,
            UTType.jpeg.identifier as CFString,
            1,
            nil
        ) else { throw RecorderExportAdapterError.thumbnailFailed }
        CGImageDestinationAddImage(
            destination,
            image,
            [kCGImageDestinationLossyCompressionQuality: 0.84] as CFDictionary
        )
        guard CGImageDestinationFinalize(destination) else {
            throw RecorderExportAdapterError.thumbnailFailed
        }
    }
}

actor RecorderProcessZIPArchiveWriter: ZIPArchiveWriting {
    private static let executableURL = URL(fileURLWithPath: "/usr/bin/zip")

    func writeArchive(
        from sourceDirectory: URL,
        to archiveURL: URL,
        plan: ZIPArchivePlan,
        cancellation: any ExportCancellationChecking
    ) async throws {
        try cancellation.checkCancellation()
        guard FileManager.default.isExecutableFile(atPath: Self.executableURL.path) else {
            throw RecorderExportAdapterError.archiveToolUnavailable
        }
        let currentPlan = try ZIPArchivePlanner.makePlan(directory: sourceDirectory, limits: plan.limits)
        guard currentPlan.entries == plan.entries,
              currentPlan.totalUncompressedBytes == plan.totalUncompressedBytes
        else { throw RecorderExportAdapterError.archivePlanChanged }

        for entry in plan.entries {
            try FileManager.default.setAttributes(
                [.modificationDate: ZIPArchivePlan.deterministicModificationDate],
                ofItemAtPath: entry.sourceURL.path
            )
        }
        for method in [ZIPCompressionMethod.stored, .deflated] {
            let entries = plan.entries.filter { $0.compressionMethod == method }
            guard !entries.isEmpty else { continue }
            let input = Data((entries.map(\.relativePath).joined(separator: "\n") + "\n").utf8)
            let process = Process()
            process.executableURL = Self.executableURL
            process.currentDirectoryURL = sourceDirectory
            process.arguments = [
                "-q", "-X", "-D",
                method == .stored ? "-0" : "-9",
                archiveURL.path,
                "-@"
            ]
            process.standardOutput = FileHandle.nullDevice
            process.standardError = FileHandle.nullDevice
            let status = try await Self.run(process, standardInput: input)
            guard status == 0 else {
                try? FileManager.default.removeItem(at: archiveURL)
                throw RecorderExportAdapterError.archiveFailed(status)
            }
        }
        try cancellation.checkCancellation()
        let finalPlan = try ZIPArchivePlanner.makePlan(directory: sourceDirectory, limits: plan.limits)
        guard finalPlan.entries == plan.entries,
              finalPlan.totalUncompressedBytes == plan.totalUncompressedBytes
        else {
            try? FileManager.default.removeItem(at: archiveURL)
            throw RecorderExportAdapterError.archivePlanChanged
        }
    }

    private static func run(_ process: Process, standardInput: Data) async throws -> Int32 {
        let pipe = Pipe()
        process.standardInput = pipe
        return try await withTaskCancellationHandler {
            try Task<Never, Never>.checkCancellation()
            return try await withCheckedThrowingContinuation { continuation in
                process.terminationHandler = { completed in
                    continuation.resume(returning: completed.terminationStatus)
                }
                do {
                    try process.run()
                    pipe.fileHandleForWriting.write(standardInput)
                    pipe.fileHandleForWriting.closeFile()
                    if Task<Never, Never>.isCancelled { process.terminate() }
                } catch {
                    pipe.fileHandleForWriting.closeFile()
                    process.terminationHandler = nil
                    continuation.resume(throwing: error)
                }
            }
        } onCancel: {
            if process.isRunning { process.terminate() }
        }
    }
}
