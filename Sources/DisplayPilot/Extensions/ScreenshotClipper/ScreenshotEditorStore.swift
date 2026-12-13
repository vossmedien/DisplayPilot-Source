import CoreGraphics
import Foundation

@MainActor
final class ScreenshotEditorStore: ObservableObject {
    let originalImage: CGImage
    /// Text height as a fraction of the capture height, so the canvas preview and
    /// the pixel export keep the same relative text size.
    let defaultTextFontRatio: Double
    @Published var selectedTool: ScreenshotAnnotationTool = .select
    @Published var textValue = ""
    @Published var textInsertionPoint: ScreenshotNormalizedPoint?
    @Published private(set) var crop = ScreenshotNormalizedRect.full
    @Published private(set) var operations: [ScreenshotEditOperation] = []
    @Published private(set) var selection: UUID?
    @Published private(set) var editingTextID: UUID?
    @Published var background: ScreenshotBackgroundStyle = .none
    @Published var addsShadow = false
    @Published var isRendering = false
    @Published var isProcessingImage = false
    @Published var error: String?

    private var undoStack: [ScreenshotEditorSnapshot] = []
    private var redoStack: [ScreenshotEditorSnapshot] = []
    private var moveOrigin: ScreenshotEditOperation?
    private var hasMoveUndo = false
    let renderer: ScreenshotEditorRenderer

    init(image: CGImage, renderer: ScreenshotEditorRenderer = ScreenshotEditorRenderer()) {
        originalImage = image
        defaultTextFontRatio = Self.defaultTextFontRatio(for: image)
        self.renderer = renderer
    }

    var canUndo: Bool { !undoStack.isEmpty }
    var canRedo: Bool { !redoStack.isEmpty }

    var selectedOperation: ScreenshotEditOperation? {
        guard let selection else { return nil }
        return operations.first { $0.id == selection }
    }

    /// `minimumExtent` is the normalized size of the smallest accepted stroke; the
    /// editor passes a few display points so a tall, scrolling canvas accepts short
    /// strokes. Crops need ten times that extent on both axes.
    func commitDrag(
        from start: ScreenshotNormalizedPoint,
        to end: ScreenshotNormalizedPoint,
        points: [ScreenshotNormalizedPoint],
        minimumExtent: CGSize = CGSize(width: 0.005, height: 0.005)
    ) {
        let rect = ScreenshotNormalizedRect(from: start, to: end)
        let minimum = (x: Double(minimumExtent.width), y: Double(minimumExtent.height))
        let hasExtent = selectedTool == .freehand
            ? points.contains { abs($0.x - start.x) >= minimum.x || abs($0.y - start.y) >= minimum.y }
            : rect.width >= minimum.x || rect.height >= minimum.y
        guard hasExtent else { return }
        pushUndo()
        if selectedTool == .crop {
            guard rect.width >= minimum.x * 10, rect.height >= minimum.y * 10 else { restoreLastUndo(); return }
            crop = rect
        } else if let operation = ScreenshotEditOperation(tool: selectedTool, from: start, to: end, points: points) {
            operations.append(operation)
            selection = operation.id
        } else {
            restoreLastUndo()
        }
    }

    func select(_ id: UUID?) {
        if let id, !operations.contains(where: { $0.id == id }) { return }
        guard selection != id else { return }
        selection = id
        if let editingTextID, editingTextID != id {
            cancelTextEditing()
        }
    }

    // MARK: Moving

    /// Remembers the element as it was when the drag started, so every drag update
    /// is one translation of the original instead of accumulating rounding drift.
    @discardableResult
    func beginMove(_ id: UUID) -> Bool {
        guard let operation = operations.first(where: { $0.id == id }) else { return false }
        select(id)
        moveOrigin = operation
        hasMoveUndo = false
        return true
    }

    func moveSelection(by delta: CGSize) {
        guard let origin = moveOrigin else { return }
        if !hasMoveUndo {
            guard delta.width != 0 || delta.height != 0 else { return }
            pushUndo()
            hasMoveUndo = true
        }
        guard let index = operations.firstIndex(where: { $0.id == origin.id }) else { return }
        operations[index] = origin.translated(by: delta)
    }

    func endMove() {
        moveOrigin = nil
        hasMoveUndo = false
    }

    // MARK: Elements

    func deleteSelection() {
        guard let selection, operations.contains(where: { $0.id == selection }) else { return }
        pushUndo()
        operations.removeAll { $0.id == selection }
        if editingTextID == selection {
            cancelTextEditing()
        }
        self.selection = nil
    }

    // MARK: Text

    func beginTextEditing(_ id: UUID) {
        guard let operation = operations.first(where: { $0.id == id }),
              case .text(_, _, let value, _) = operation else { return }
        select(id)
        editingTextID = id
        textValue = value
        textInsertionPoint = nil
        selectedTool = .text
    }

    func cancelTextEditing() {
        guard editingTextID != nil else { return }
        editingTextID = nil
        textValue = ""
    }

    func setTextInsertionPoint(_ point: ScreenshotNormalizedPoint) {
        textInsertionPoint = point
        selection = nil
        if editingTextID != nil {
            cancelTextEditing()
        }
    }

    /// Inserts a new text element at `point`, or replaces the value of the text
    /// element that is currently being edited while keeping its position and size.
    func commitText(at point: ScreenshotNormalizedPoint) {
        let value = String(textValue.trimmingCharacters(in: .whitespacesAndNewlines).prefix(500))
        guard !value.isEmpty else { return }
        pushUndo()
        if let editingTextID,
           let index = operations.firstIndex(where: { $0.id == editingTextID }),
           case .text(let id, let existingPoint, _, let fontSize) = operations[index] {
            operations[index] = .text(id: id, point: existingPoint, value: value, fontSize: fontSize)
            selection = id
        } else {
            let operation = ScreenshotEditOperation.text(
                id: UUID(),
                point: point,
                value: value,
                fontSize: defaultTextFontRatio
            )
            operations.append(operation)
            selection = operation.id
        }
        editingTextID = nil
        textValue = ""
        textInsertionPoint = nil
    }

    // MARK: Undo

    func undo() {
        guard let snapshot = undoStack.popLast() else { return }
        cancelTextEditing()
        redoStack.append(currentSnapshot)
        apply(snapshot)
    }

    func redo() {
        guard let snapshot = redoStack.popLast() else { return }
        cancelTextEditing()
        undoStack.append(currentSnapshot)
        apply(snapshot)
    }

    func reset() {
        guard crop != .full || !operations.isEmpty || background != .none || addsShadow else { return }
        pushUndo()
        crop = .full
        operations = []
        background = .none
        addsShadow = false
        selection = nil
        editingTextID = nil
        textValue = ""
        textInsertionPoint = nil
    }

    var currentSnapshot: ScreenshotEditorSnapshot {
        .init(crop: crop, operations: operations, background: background, addsShadow: addsShadow)
    }

    func pushUndo() {
        undoStack.append(currentSnapshot)
        if undoStack.count > 50 { undoStack.removeFirst(undoStack.count - 50) }
        redoStack.removeAll(keepingCapacity: true)
    }

    private func restoreLastUndo() {
        guard let snapshot = undoStack.popLast() else { return }
        apply(snapshot)
    }

    private func apply(_ snapshot: ScreenshotEditorSnapshot) {
        crop = snapshot.crop
        operations = snapshot.operations
        background = snapshot.background
        addsShadow = snapshot.addsShadow
        if let selection, !operations.contains(where: { $0.id == selection }) {
            self.selection = nil
        }
        if let editingTextID, !operations.contains(where: { $0.id == editingTextID }) {
            cancelTextEditing()
        }
        objectWillChange.send()
    }
}
