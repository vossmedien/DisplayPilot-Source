import Foundation

public struct TimelineHistory: Sendable {
    private var undoStack: [RecorderProjectDocument] = []
    private var redoStack: [RecorderProjectDocument] = []
    private let capacity: Int

    public init(capacity: Int = 100) {
        self.capacity = max(capacity, 1)
    }

    public var canUndo: Bool { !undoStack.isEmpty }
    public var canRedo: Bool { !redoStack.isEmpty }

    public mutating func record(_ document: RecorderProjectDocument) {
        undoStack.append(document)
        if undoStack.count > capacity { undoStack.removeFirst(undoStack.count - capacity) }
        redoStack.removeAll(keepingCapacity: true)
    }

    public mutating func undo(current: RecorderProjectDocument) -> RecorderProjectDocument? {
        guard let previous = undoStack.popLast() else { return nil }
        redoStack.append(current)
        return previous
    }

    public mutating func redo(current: RecorderProjectDocument) -> RecorderProjectDocument? {
        guard let next = redoStack.popLast() else { return nil }
        undoStack.append(current)
        return next
    }
}
