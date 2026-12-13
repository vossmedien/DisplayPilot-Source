import CoreGraphics
import Foundation

struct FinderCutPasteOriginalShortcut: Equatable, Sendable {
    let keyCode: CGKeyCode
    let flagsRawValue: UInt64

    var flags: CGEventFlags { CGEventFlags(rawValue: flagsRawValue) }
}

final class FinderCutPastePendingActionOwner: @unchecked Sendable {
    struct Identifier: Hashable, Sendable {
        fileprivate let value: UInt64
    }

    enum Claim: Equatable, Sendable {
        case active(FinderCutPasteOriginalShortcut)
        case expired(FinderCutPasteOriginalShortcut)
        case missing
    }

    private struct Entry: Sendable {
        let shortcut: FinderCutPasteOriginalShortcut
        let deadlineNanoseconds: UInt64
    }

    private let lock = NSLock()
    private var nextIdentifier: UInt64 = 0
    private var entries: [Identifier: Entry] = [:]

    func register(
        shortcut: FinderCutPasteOriginalShortcut,
        nowNanoseconds: UInt64,
        deadlineNanoseconds: UInt64
    ) -> Identifier {
        lock.withLock {
            nextIdentifier &+= 1
            let identifier = Identifier(value: nextIdentifier)
            entries[identifier] = Entry(
                shortcut: shortcut,
                deadlineNanoseconds: FinderCutPasteTime.adding(
                    deadlineNanoseconds,
                    to: nowNanoseconds
                )
            )
            return identifier
        }
    }

    func claim(
        _ identifier: Identifier,
        nowNanoseconds: UInt64
    ) -> Claim {
        lock.withLock {
            guard let entry = entries.removeValue(forKey: identifier) else { return .missing }
            return nowNanoseconds <= entry.deadlineNanoseconds
                ? .active(entry.shortcut)
                : .expired(entry.shortcut)
        }
    }

    func claimForReplay(_ identifier: Identifier) -> FinderCutPasteOriginalShortcut? {
        lock.withLock { entries.removeValue(forKey: identifier)?.shortcut }
    }

    func claimExpired(nowNanoseconds: UInt64) -> [FinderCutPasteOriginalShortcut] {
        lock.withLock {
            let identifiers = entries.compactMap { identifier, entry in
                nowNanoseconds > entry.deadlineNanoseconds ? identifier : nil
            }.sorted { $0.value < $1.value }
            return identifiers.compactMap { entries.removeValue(forKey: $0)?.shortcut }
        }
    }

    func drainForReplay() -> [FinderCutPasteOriginalShortcut] {
        lock.withLock {
            let values = entries
                .sorted { $0.key.value < $1.key.value }
                .map(\.value.shortcut)
            entries.removeAll(keepingCapacity: true)
            return values
        }
    }

    var pendingCount: Int {
        lock.withLock { entries.count }
    }
}
