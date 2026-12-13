import Combine
import Foundation

@MainActor
final class SensitiveClipboardVaultStore: ObservableObject {
    @Published private(set) var records: [SensitiveClipboardVaultRecord] = []
    @Published private(set) var isUnlocked = false
    @Published private(set) var isWorking = false
    @Published private(set) var error: String?
    @Published var pendingItemName: ClipboardItemNameEditRequest?
    private let service: any SensitiveClipboardVaultStoring
    private let copyRecord: @MainActor @Sendable (SensitiveClipboardVaultRecord) async throws -> Void
    private let notificationCenter: NotificationCenter
    private var libraryCancellable: AnyCancellable?
    private var operationTask: Task<Void, Never>?
    private var lockTask: Task<Void, Never>?
    private var generation: UInt64 = 0
    private var refreshPending = false

    init(
        service: any SensitiveClipboardVaultStoring = SensitiveClipboardVaultService.shared,
        notificationCenter: NotificationCenter = .default,
        copyRecord: @escaping @MainActor @Sendable (SensitiveClipboardVaultRecord) async throws -> Void = {
            try await ClipboardCopyCenter.shared.copyProtectedRecord($0)
        }
    ) {
        self.service = service
        self.notificationCenter = notificationCenter
        self.copyRecord = copyRecord
        libraryCancellable = notificationCenter.publisher(for: .displayPilotClipboardLibraryDidChange)
            .sink { @Sendable [weak self] notification in
                // This store posts with itself as sender so sync and other views
                // learn about unlocks and edits. Its own state is already current;
                // re-reading would race the operation that posted the change.
                let sender = notification.object.map { ObjectIdentifier($0 as AnyObject) }
                Task { @MainActor [weak self] in
                    guard let self, sender != ObjectIdentifier(self) else { return }
                    self.libraryDidChange()
                }
            }
    }

    @discardableResult
    func unlock() -> Task<Void, Never>? {
        guard !isUnlocked, !isWorking else { return nil }
        return load(unlocking: true)
    }

    func lock() {
        pendingItemName = nil
        generation &+= 1
        operationTask?.cancel()
        operationTask = nil
        refreshPending = false
        records.removeAll()
        isUnlocked = false
        isWorking = false
        // A subsequent explicit unlock waits for authentication invalidation.
        let previousLock = lockTask
        lockTask = Task { [service] in
            await previousLock?.value
            await service.lock()
        }
    }

    @discardableResult
    func libraryDidChange() -> Task<Void, Never>? {
        guard isUnlocked || isWorking else { return nil }
        refreshPending = true
        guard isUnlocked, !isWorking else { return nil }
        refreshPending = false
        return load(unlocking: false)
    }

    @discardableResult
    func copy(_ record: SensitiveClipboardVaultRecord) -> Task<Void, Never>? { perform(.copy, record: record) }
    @discardableResult
    func delete(_ record: SensitiveClipboardVaultRecord) -> Task<Void, Never>? { perform(.delete, record: record) }

    func beginRenaming(_ record: SensitiveClipboardVaultRecord) {
        guard isUnlocked, !isWorking else { return }
        pendingItemName = ClipboardItemNameEditRequest(
            itemID: record.id, customName: record.customName?.value, automaticName: record.title
        )
    }

    func saveName(_ request: ClipboardItemNameEditRequest, value: String?) async throws {
        guard isUnlocked, !isWorking, pendingItemName?.id == request.id else { throw CancellationError() }
        let token = beginOperation()
        defer { finishOperation(token) }
        let updated = try await service.rename(id: request.itemID, name: value)
        guard isCurrent(token), isUnlocked else { throw CancellationError() }
        if let index = records.firstIndex(where: { $0.id == updated.id }) { records[index] = updated }
        pendingItemName = nil
        notificationCenter.post(name: .displayPilotClipboardLibraryDidChange, object: self)
    }

    private func load(unlocking: Bool) -> Task<Void, Never> {
        let token = beginOperation()
        let previousLock = lockTask
        let task = Task { [weak self] in
            guard let self else { return }
            defer { self.finishOperation(token) }
            await previousLock?.value
            guard self.isCurrent(token) else { return }
            do {
                let loaded: [SensitiveClipboardVaultRecord]
                if unlocking {
                    loaded = try await self.service.records(reason: L10n.string(
                        "clipboard.vault.auth.open", "Geschützten Zwischenablage-Tresor öffnen"
                    ))
                } else {
                    let snapshot = try await self.service.recordsIfUnlocked()
                    guard self.isCurrent(token) else { return }
                    guard let snapshot else { self.lock(); return }
                    loaded = snapshot
                }
                guard self.isCurrent(token) else { return }
                // A library change during this read requires another snapshot.
                // Do not briefly restore entries removed by that newer change.
                if !self.refreshPending { self.records = loaded }
                self.isUnlocked = true
                if unlocking {
                    self.notificationCenter.post(name: .displayPilotClipboardLibraryDidChange, object: self)
                }
            } catch {
                guard self.isCurrent(token) else { return }
                if !(error is CancellationError) {
                    self.error = PrivacyRedactor.redactSensitiveText(error.localizedDescription)
                }
                self.lock()
            }
        }
        operationTask = task
        return task
    }

    private enum RecordAction { case copy, delete }

    private func perform(_ action: RecordAction, record: SensitiveClipboardVaultRecord) -> Task<Void, Never>? {
        guard isUnlocked, !isWorking,
              let currentRecord = records.first(where: { $0.id == record.id }) else { return nil }
        let token = beginOperation()
        let task = Task { [weak self] in
            guard let self else { return }
            defer { self.finishOperation(token) }
            guard self.isCurrent(token), self.isUnlocked else { return }
            do {
                switch action {
                case .copy:
                    let snapshot = try await self.service.recordsIfUnlocked()
                    guard self.isCurrent(token), self.isUnlocked else { return }
                    guard let snapshot else { self.lock(); return }
                    guard let latest = snapshot.first(where: { $0.id == currentRecord.id }) else {
                        self.records = snapshot
                        return
                    }
                    try await self.copyRecord(latest)
                case .delete:
                    try await self.service.delete(
                        id: currentRecord.id,
                        reason: L10n.string("clipboard.vault.auth.delete", "Eintrag aus dem geschützten Tresor löschen")
                    )
                }
                guard self.isCurrent(token), self.isUnlocked else { return }
                if case .delete = action {
                    self.records.removeAll { $0.id == currentRecord.id }
                    self.notificationCenter.post(name: .displayPilotClipboardLibraryDidChange, object: self)
                }
                self.refreshPending = true
            } catch {
                guard self.isCurrent(token) else { return }
                if !(error is CancellationError) {
                    self.error = PrivacyRedactor.redactSensitiveText(error.localizedDescription)
                }
                if case .delete = action { self.lock() }
            }
        }
        operationTask = task
        return task
    }

    private func beginOperation() -> UInt64 {
        generation &+= 1
        isWorking = true
        error = nil
        return generation
    }

    private func isCurrent(_ token: UInt64) -> Bool {
        generation == token && !Task.isCancelled
    }

    private func finishOperation(_ token: UInt64) {
        guard generation == token else { return }
        operationTask = nil
        isWorking = false
        if isUnlocked, refreshPending { libraryDidChange() }
    }
}
