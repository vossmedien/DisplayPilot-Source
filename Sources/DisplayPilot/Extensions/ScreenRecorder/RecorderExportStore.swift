import AppKit
import Foundation
import RecorderCore
import RecorderExport
import UniformTypeIdentifiers

enum RecorderExportPhase: Equatable, Sendable {
    case idle
    case recovering
    case rendering
    case packaging
    case completed
    case cancelled
    case failed(String)

    var isRunning: Bool {
        self == .recovering || self == .rendering || self == .packaging
    }
}

struct RecorderExportResultSummary: Equatable, Sendable {
    var outputURL: URL
    var byteCount: Int64
    var sha256: String
    var videoID: UUID?
    var revision: Int?
}

private struct RecorderExportDraft {
    var format: ExportFormat
    var outputProfile: RecorderPreferredExportProfile
    var title: String
    var videoDescription: String
    var language: String
    var revision: Int
    var burnsInCaptions: Bool
}

@MainActor
final class RecorderExportStore: ObservableObject {
    @Published var format: ExportFormat = .mp4H264AAC
    @Published var outputProfile: RecorderPreferredExportProfile = .mp4 {
        didSet {
            switch outputProfile {
            case .mp4: format = .mp4H264AAC
            case .mov: format = .movHEVCAAC
            case .gif: break
            }
        }
    }
    @Published var title = ""
    @Published var videoDescription = ""
    @Published var language = "de-DE"
    @Published var revision = 1
    @Published var burnsInCaptions = false
    @Published var phase: RecorderExportPhase = .idle
    @Published var result: RecorderExportResultSummary?
    @Published var resultActionError: String?
    @Published var progressFraction = 0.0
    @Published var hasPendingRecoveryFailure = false
    @Published private(set) var isChoosingDestination = false
    @Published private(set) var isExportTaskActive = false

    private let mediaExporter = RecorderAVExportService()
    private let gifExporter = RecorderGIFExportService()
    private let packageBuilder = DPVideoPackageBuilder()
    let artifactInspector = RecorderExportArtifactInspector()
    let recoveryJournal: FileExportRecoveryJournal
    private var exportTask: Task<Void, Never>?
    var recoveryTask: Task<Void, Never>?
    private var configuredProjectID: UUID?
    private var draftsByProjectID: [UUID: RecorderExportDraft] = [:]

    init() {
        recoveryJournal = Self.makeRecoveryJournal()
        phase = .recovering
        recoveryTask = Task { @MainActor [weak self] in
            await self?.restoreInterruptedExport()
        }
    }

    var canStartExport: Bool {
        !phase.isRunning
            && !hasPendingRecoveryFailure
            && !isChoosingDestination
            && !isExportTaskActive
    }

    var hasActiveWork: Bool {
        phase.isRunning || isChoosingDestination || isExportTaskActive
    }

    var preventsProjectSwitch: Bool {
        hasActiveWork || hasPendingRecoveryFailure
    }

    func configure(
        projectID: UUID,
        projectTitle: String,
        preferredProfile: RecorderPreferredExportProfile = .mp4
    ) {
        guard configuredProjectID != projectID else {
            if title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                title = projectTitle
            }
            return
        }
        let hadConfiguredProject = configuredProjectID != nil
        if let configuredProjectID {
            draftsByProjectID[configuredProjectID] = currentDraft
        }
        configuredProjectID = projectID
        if let draft = draftsByProjectID[projectID] {
            apply(draft)
        } else {
            title = projectTitle
            videoDescription = ""
            revision = 1
            burnsInCaptions = false
            outputProfile = preferredProfile
        }
        if hadConfiguredProject, !hasPendingRecoveryFailure {
            phase = .idle
            result = nil
            resultActionError = nil
            progressFraction = 0
        }
    }

    private var currentDraft: RecorderExportDraft {
        RecorderExportDraft(
            format: format,
            outputProfile: outputProfile,
            title: title,
            videoDescription: videoDescription,
            language: language,
            revision: revision,
            burnsInCaptions: burnsInCaptions
        )
    }

    private func apply(_ draft: RecorderExportDraft) {
        format = draft.format
        outputProfile = draft.outputProfile
        title = draft.title
        videoDescription = draft.videoDescription
        language = draft.language
        revision = draft.revision
        burnsInCaptions = draft.burnsInCaptions
    }

    func exportMedia(
        document: RecorderProjectDocument,
        bundleURL: URL,
        suggestedName: String
    ) async {
        guard beginDestinationSelection() else { return }
        defer { isChoosingDestination = false }
        let selectedFormat = format
        let shouldBurnInCaptions = burnsInCaptions
        let fileExtension = selectedFormat == .mp4H264AAC ? "mp4" : "mov"
        guard let destination = await destinationURL(
            suggestedName: suggestedName,
            fileExtension: fileExtension,
            contentType: selectedFormat == .mp4H264AAC ? .mpeg4Movie : .quickTimeMovie
        ) else { return }
        let transaction = ExportRecoveryRecord(
            projectID: document.manifest.projectID,
            kind: .media,
            destinationURL: destination
        )
        startTask { [weak self] in
            guard let self else { return }
            var registered = false
            self.phase = .rendering
            self.progressFraction = 0
            let staged = transaction.stagedOutputURL
            do {
                try await self.recoveryJournal.begin(transaction)
                registered = true
                try Task.checkCancellation()
                _ = try await self.mediaExporter.export(
                    document: document,
                    bundleURL: bundleURL,
                    outputURL: staged,
                    format: selectedFormat,
                    burnsInCaptions: shouldBurnInCaptions,
                    progressHandler: { [weak self] progress in
                        await self?.setProgress(progress * 0.96)
                    }
                )
                try Task.checkCancellation()
                try await self.recoveryJournal.updatePhase(
                    transactionID: transaction.transactionID,
                    phase: .inspecting
                )
                self.progressFraction = 0.98
                let summary = try await self.artifactInspector.inspect(
                    artifactURL: staged,
                    resultURL: destination,
                    videoID: nil,
                    revision: nil
                )
                try Task.checkCancellation()
                try await self.recoveryJournal.prepareForPromotion(
                    transactionID: transaction.transactionID,
                    artifact: summary.recoveryArtifact
                )
                try Task.checkCancellation()
                try self.promote(staged, to: destination)
                self.complete(summary)
                self.resultActionError = await self.finishSuccessfulTransaction(transaction)
            } catch {
                await self.handleExportFailure(
                    error,
                    transaction: transaction,
                    wasRegistered: registered
                )
            }
        }
    }

    func exportPortablePackage(
        document: RecorderProjectDocument,
        bundleURL: URL,
        suggestedName: String
    ) async {
        guard beginDestinationSelection() else { return }
        defer { isChoosingDestination = false }
        guard let destination = await destinationURL(
            suggestedName: suggestedName,
            fileExtension: "dpvideo",
            contentType: UTType(filenameExtension: "dpvideo") ?? .zip
        ) else { return }
        let exportTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !exportTitle.isEmpty else {
            phase = .failed(L10n.string("recorder.export.titleRequired", "Für das Videopaket wird ein Titel benötigt."))
            return
        }
        let exportDescription = videoDescription
        let exportLanguage = language
        let exportRevision = max(revision, 1)
        let shouldBurnInCaptions = burnsInCaptions
        let buildProvenance = RecorderExportBuildProvenance.current(
            fallbackVersion: document.manifest.appVersion,
            fallbackBuild: document.manifest.appBuild,
            fallbackSourceCommit: document.manifest.sourceCommit
        )
        let transaction = ExportRecoveryRecord(
            projectID: document.manifest.projectID,
            kind: .portablePackage,
            destinationURL: destination
        )
        startTask { [weak self] in
            guard let self else { return }
            let fileManager = FileManager.default
            guard let transactionRoot = transaction.temporaryDirectoryURL(
                below: fileManager.temporaryDirectory
            ) else {
                self.phase = .failed(L10n.string(
                    "recorder.export.recovery.invalid",
                    "Der Exportzustand konnte nicht sicher vorbereitet werden. Starte den Export erneut."
                ))
                return
            }
            let renderedVideo = transactionRoot.appendingPathComponent("video.mp4")
            let stagedPackage = transaction.stagedOutputURL
            var registered = false
            do {
                try await self.recoveryJournal.begin(transaction)
                registered = true
                try Task.checkCancellation()
                try fileManager.createDirectory(at: transactionRoot, withIntermediateDirectories: true)
                self.phase = .rendering
                self.progressFraction = 0
                _ = try await self.mediaExporter.export(
                    document: document,
                    bundleURL: bundleURL,
                    outputURL: renderedVideo,
                    format: .mp4H264AAC,
                    burnsInCaptions: shouldBurnInCaptions,
                    progressHandler: { [weak self] progress in
                        await self?.setProgress(progress * 0.78)
                    }
                )
                try Task.checkCancellation()
                try await self.recoveryJournal.updatePhase(
                    transactionID: transaction.transactionID,
                    phase: .packaging
                )
                self.phase = .packaging
                self.progressFraction = 0.82
                let durationMs = document.manifest.timeline.durationMs
                let timestamps = Self.thumbnailTimestamps(durationMs: durationMs)
                let metadata = DPVideoExportMetadata(
                    videoID: document.manifest.projectID,
                    revision: exportRevision,
                    title: exportTitle,
                    description: exportDescription,
                    language: exportLanguage,
                    durationMs: durationMs,
                    exportedAt: Date(),
                    appVersion: buildProvenance.appVersion,
                    appBuild: buildProvenance.appBuild,
                    sourceCommit: buildProvenance.sourceCommit
                )
                let request = DPVideoExportRequest(
                    metadata: metadata,
                    videoSourceURL: renderedVideo,
                    videoFormat: .mp4H264AAC,
                    transcript: document.transcript,
                    chapters: document.chapters,
                    captionsByLanguage: [exportLanguage: document.transcript],
                    posterTimestampMs: timestamps.first ?? 0,
                    thumbnailTimestampsMs: timestamps
                )
                let built = try await self.packageBuilder.buildArchive(
                    request: request,
                    outputURL: stagedPackage,
                    thumbnailGenerator: RecorderAVThumbnailGenerator(),
                    archiveWriter: RecorderProcessZIPArchiveWriter()
                )
                try Task.checkCancellation()
                try await self.recoveryJournal.updatePhase(
                    transactionID: transaction.transactionID,
                    phase: .inspecting
                )
                self.progressFraction = 0.96
                let summary = try await self.artifactInspector.inspect(
                    artifactURL: stagedPackage,
                    resultURL: destination,
                    videoID: built.manifest.videoID,
                    revision: built.manifest.revision
                )
                try Task.checkCancellation()
                try await self.recoveryJournal.prepareForPromotion(
                    transactionID: transaction.transactionID,
                    artifact: summary.recoveryArtifact
                )
                try Task.checkCancellation()
                try self.promote(stagedPackage, to: destination)
                self.complete(summary)
                self.resultActionError = await self.finishSuccessfulTransaction(transaction)
            } catch {
                await self.handleExportFailure(
                    error,
                    transaction: transaction,
                    wasRegistered: registered
                )
            }
        }
    }

    func exportGIF(
        document: RecorderProjectDocument,
        bundleURL: URL,
        suggestedName: String,
        plan: RecorderGIFExportPlan
    ) async {
        guard beginDestinationSelection() else { return }
        defer { isChoosingDestination = false }
        guard let destination = await destinationURL(
            suggestedName: suggestedName,
            fileExtension: "gif",
            contentType: .gif
        ) else { return }
        let transaction = ExportRecoveryRecord(
            projectID: document.manifest.projectID,
            kind: .animatedGIF,
            destinationURL: destination
        )
        startTask { [weak self] in
            guard let self else { return }
            var registered = false
            self.phase = .rendering
            self.progressFraction = 0
            let staged = transaction.stagedOutputURL
            do {
                try await self.recoveryJournal.begin(transaction)
                registered = true
                try Task.checkCancellation()
                try await self.gifExporter.export(
                    document: document,
                    bundleURL: bundleURL,
                    outputURL: staged,
                    plan: plan,
                    progressHandler: { [weak self] progress in
                        await self?.setProgress(progress * 0.96)
                    }
                )
                try Task.checkCancellation()
                try await self.recoveryJournal.updatePhase(
                    transactionID: transaction.transactionID,
                    phase: .inspecting
                )
                self.progressFraction = 0.98
                let summary = try await self.artifactInspector.inspect(
                    artifactURL: staged,
                    resultURL: destination,
                    videoID: nil,
                    revision: nil
                )
                try await self.recoveryJournal.prepareForPromotion(
                    transactionID: transaction.transactionID,
                    artifact: summary.recoveryArtifact
                )
                try Task.checkCancellation()
                try self.promote(staged, to: destination)
                self.complete(summary)
                self.resultActionError = await self.finishSuccessfulTransaction(transaction)
            } catch {
                await self.handleExportFailure(
                    error,
                    transaction: transaction,
                    wasRegistered: registered
                )
            }
        }
    }

    func cancel() {
        exportTask?.cancel()
    }

    func resetResult() {
        guard canStartExport else { return }
        phase = .idle
        result = nil
        resultActionError = nil
        progressFraction = 0
    }

    func revealResult() {
        guard let result else { return }
        resultActionError = nil
        NSWorkspace.shared.activateFileViewerSelecting([result.outputURL])
    }

    var canOpenResult: Bool {
        guard let result else { return false }
        return ["mp4", "mov", "gif"].contains(result.outputURL.pathExtension.lowercased())
    }

    func openResult() {
        guard let result, canOpenResult else { return }
        resultActionError = nil
        guard NSWorkspace.shared.open(result.outputURL) else {
            resultActionError = L10n.string(
                "recorder.export.openFailed",
                "Die exportierte Videodatei konnte nicht mit der Standard-App geöffnet werden."
            )
            return
        }
    }

    private func startTask(_ operation: @escaping @MainActor @Sendable () async -> Void) {
        exportTask?.cancel()
        result = nil
        resultActionError = nil
        progressFraction = 0
        isExportTaskActive = true
        exportTask = Task { @MainActor [weak self] in
            await operation()
            self?.exportTask = nil
            self?.isExportTaskActive = false
        }
    }

    func beginDestinationSelection() -> Bool {
        guard canStartExport else { return false }
        isChoosingDestination = true
        return true
    }
    func endDestinationSelection() { isChoosingDestination = false }
    private func setProgress(_ value: Double) {
        progressFraction = min(max(value, progressFraction), 1)
    }

    func destinationURL(
        suggestedName: String,
        fileExtension: String,
        contentType: UTType
    ) async -> URL? {
        let panel = NSSavePanel()
        panel.canCreateDirectories = true
        panel.allowedContentTypes = [contentType]
        panel.isExtensionHidden = false
        panel.nameFieldStringValue = Self.safeSuggestedName(suggestedName) + "." + fileExtension
        let response = await withCheckedContinuation { continuation in
            panel.begin { continuation.resume(returning: $0) }
        }
        guard response == .OK, let url = panel.url else { return nil }
        return url.deletingPathExtension().appendingPathExtension(fileExtension).standardizedFileURL
    }

    private func promote(_ staged: URL, to destination: URL) throws {
        if FileManager.default.fileExists(atPath: destination.path) {
            _ = try FileManager.default.replaceItemAt(
                destination,
                withItemAt: staged,
                backupItemName: nil,
                options: []
            )
        } else {
            try FileManager.default.moveItem(at: staged, to: destination)
        }
    }

}
