import Combine
import Foundation
import LicenseCore
import RecorderCore

@MainActor
final class RecorderProjectEditorStore: ObservableObject {
    typealias Now = @Sendable () -> Date
    typealias Sleep = @Sendable (Duration) async throws -> Void

    @Published var selectedProjectURL: URL?
    @Published var document: RecorderProjectDocument?
    @Published var status: RecorderProjectEditorStatus = .closed
    @Published var recoveryNotice: RecorderProjectRecoveryNotice?
    @Published var isDirty = false
    @Published var isSaving = false
    @Published var lastErrorMessage: String?
    @Published var playheadMs: Int64 = 0 {
        didSet {
            let duration = document?.manifest.timeline.durationMs ?? 0
            let clamped = min(max(playheadMs, 0), duration)
            if clamped != playheadMs { playheadMs = clamped }
        }
    }
    @Published var selection = RecorderProjectEditorSelection()

    let persistence: any RecorderProjectPersisting
    let now: Now
    let sleep: Sleep
    let autosaveDelay: Duration
    let historyCapacity: Int
    let productAccessProvider: @MainActor (ProductCapability) -> Bool
    var history: TimelineHistory
    var mutationGeneration: UInt64 = 0
    var loadGeneration: UInt64 = 0
    var autosaveTask: Task<Void, Never>?
    var saveWaiters: [CheckedContinuation<Void, Never>] = []
    private var uiQATimelineSelectionMaximumDurationMs: Int64?

    convenience init(
        projectStore: RecorderProjectStore = RecorderProjectStore(),
        historyCapacity: Int = 100,
        autosaveDelay: Duration = .milliseconds(750),
        now: @escaping Now = { Date() },
        sleep: @escaping Sleep = { delay in try await Task.sleep(for: delay) },
        productAccessProvider: @escaping @MainActor (ProductCapability) -> Bool = { _ in true }
    ) {
        self.init(
            persistence: projectStore,
            historyCapacity: historyCapacity,
            autosaveDelay: autosaveDelay,
            now: now,
            sleep: sleep,
            productAccessProvider: productAccessProvider
        )
    }

    init(
        persistence: any RecorderProjectPersisting,
        historyCapacity: Int = 100,
        autosaveDelay: Duration = .milliseconds(750),
        now: @escaping Now = { Date() },
        sleep: @escaping Sleep = { delay in try await Task.sleep(for: delay) },
        productAccessProvider: @escaping @MainActor (ProductCapability) -> Bool = { _ in true }
    ) {
        self.persistence = persistence
        self.historyCapacity = max(historyCapacity, 1)
        self.history = TimelineHistory(capacity: max(historyCapacity, 1))
        self.autosaveDelay = autosaveDelay
        self.now = now
        self.sleep = sleep
        self.productAccessProvider = productAccessProvider
    }

    var canUndo: Bool { history.canUndo }
    var canRedo: Bool { history.canRedo }

    func requireEditingAccess() throws {
        guard productAccessProvider(.editProject) else {
            throw RecorderProjectEditorStoreError.productAccessRequired
        }
    }

    func load(from projectURL: URL) async throws {
        loadGeneration &+= 1
        let requestedLoadGeneration = loadGeneration
        guard projectURL.pathExtension.lowercased() == RecorderProjectLayout.bundleExtension else {
            setFailure("Das Projekt konnte nicht geöffnet werden.")
            throw RecorderProjectEditorStoreError.unsupportedProjectURL
        }
        if isDirty {
            try await saveNow()
            guard loadGeneration == requestedLoadGeneration else {
                throw CancellationError()
            }
            guard !isDirty else { throw RecorderProjectEditorStoreError.projectAlreadyHasUnsavedChanges }
        }

        autosaveTask?.cancel()
        autosaveTask = nil
        status = .loading
        lastErrorMessage = nil
        do {
            let loaded = try await persistence.load(from: projectURL.standardizedFileURL)
            guard loadGeneration == requestedLoadGeneration else {
                throw CancellationError()
            }
            try RecorderProjectValidator.validate(loaded)
            selectedProjectURL = projectURL.standardizedFileURL
            document = loaded
            history = TimelineHistory(capacity: historyCapacity)
            mutationGeneration = 0
            isDirty = false
            playheadMs = 0
            selection = RecorderProjectEditorSelection()
            applyConfiguredUIQATimelineSelection()
            refreshRecoveryPresentation(for: loaded)
        } catch {
            guard loadGeneration == requestedLoadGeneration else {
                throw CancellationError()
            }
            if error is CancellationError {
                refreshRecoveryPresentation(for: document)
                throw error
            }
            setFailure("Das Projekt konnte nicht geöffnet werden.")
            throw error
        }
    }

    func close(discardingUnsavedChanges: Bool = false) async throws {
        loadGeneration &+= 1
        if isDirty, !discardingUnsavedChanges {
            try await saveNow()
            guard !isDirty else { throw RecorderProjectEditorStoreError.projectAlreadyHasUnsavedChanges }
        }
        autosaveTask?.cancel()
        autosaveTask = nil
        selectedProjectURL = nil
        document = nil
        history = TimelineHistory(capacity: historyCapacity)
        mutationGeneration = 0
        isDirty = false
        playheadMs = 0
        selection = RecorderProjectEditorSelection()
        recoveryNotice = nil
        lastErrorMessage = nil
        status = .closed
    }

    func cancelPendingLoad() {
        loadGeneration &+= 1
        refreshRecoveryPresentation(for: document)
    }

    func setPlayhead(_ timeMs: Int64) {
        playheadMs = timeMs
    }

    func select(clipIDs: Set<UUID>, timeRange: MillisecondRange? = nil) {
        let validIDs = Set(document?.manifest.timeline.tracks.flatMap(\.clips).map(\.id) ?? [])
        selection = RecorderProjectEditorSelection(
            clipIDs: clipIDs.intersection(validIDs),
            timeRange: timeRange
        )
    }

    func clearSelection() {
        selection = RecorderProjectEditorSelection()
    }

    func configureTimelineSelectionForUIQA(maximumDurationMs: Int64) {
        uiQATimelineSelectionMaximumDurationMs = max(maximumDurationMs, 1)
        applyConfiguredUIQATimelineSelection()
    }

    private func applyConfiguredUIQATimelineSelection() {
        guard let maximumDurationMs = uiQATimelineSelectionMaximumDurationMs,
              let durationMs = document?.manifest.timeline.durationMs,
              durationMs > 0,
              let range = try? MillisecondRange(
                startMs: 0,
                endMs: min(durationMs, maximumDurationMs)
              )
        else { return }
        selection = RecorderProjectEditorSelection(clipIDs: [], timeRange: range)
    }

    func selectedClipID(for trackType: TimelineTrackType) -> UUID? {
        guard let document,
              let targetTrack = document.manifest.timeline.tracks.first(where: { $0.type == trackType })
        else { return nil }

        let directlySelected = targetTrack.clips.filter { selection.clipIDs.contains($0.id) }
        if directlySelected.count == 1 { return directlySelected[0].id }
        if directlySelected.count > 1 { return nil }

        let selectedClips = document.manifest.timeline.tracks
            .flatMap(\.clips)
            .filter { selection.clipIDs.contains($0.id) }
        let linkedGroups = Set(selectedClips.compactMap(\.linkedGroupID))
        if linkedGroups.count == 1, let linkedGroup = linkedGroups.first {
            let matches = targetTrack.clips.filter { $0.linkedGroupID == linkedGroup }
            if matches.count == 1 { return matches[0].id }
        }

        if selection.clipIDs.isEmpty, let range = selection.timeRange {
            let matches = targetTrack.clips.filter {
                $0.projectStartMs == range.startMs && $0.projectEndMs == range.endMs
            }
            if matches.count == 1 { return matches[0].id }
        }
        return nil
    }

    func selectedClip(for trackType: TimelineTrackType) -> TimelineClip? {
        guard let clipID = selectedClipID(for: trackType) else { return nil }
        return document?.manifest.timeline.tracks
            .first(where: { $0.type == trackType })?
            .clips.first(where: { $0.id == clipID })
    }

}
