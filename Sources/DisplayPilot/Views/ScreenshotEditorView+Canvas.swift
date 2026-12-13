import CoreGraphics
import SwiftUI

extension ScreenshotEditorView {
    func annotationCanvas(size: CGSize) -> some View {
        let operations = store.operations
        let crop = store.crop
        let isCropping = store.selectedTool == .crop
        let selection = store.selectedOperation
        let insertionPoint = store.textInsertionPoint
        let showsInsertionPoint = store.selectedTool == .text
        let draftOperation = if let dragStart, let dragEnd {
            ScreenshotEditOperation(tool: store.selectedTool, from: dragStart, to: dragEnd, points: dragPoints)
        } else {
            Optional<ScreenshotEditOperation>.none
        }
        let draft = if let dragStart, let dragEnd {
            ScreenshotNormalizedRect(from: dragStart, to: dragEnd)
        } else {
            Optional<ScreenshotNormalizedRect>.none
        }
        return Canvas { @Sendable context, _ in
            for operation in operations {
                ScreenshotAnnotationCanvasRenderer.draw(
                    operation,
                    context: &context,
                    size: size
                )
            }
            if crop != .full {
                let cropRect = ScreenshotAnnotationCanvasRenderer.rect(crop, size: size)
                var outside = Path(CGRect(origin: .zero, size: size))
                outside.addRect(cropRect)
                context.fill(outside, with: .color(.black.opacity(0.42)), style: FillStyle(eoFill: true))
                context.stroke(Path(cropRect), with: .color(.yellow), lineWidth: 2)
            }
            if let draftOperation {
                ScreenshotAnnotationCanvasRenderer.draw(draftOperation, context: &context, size: size)
            } else if let draft, isCropping {
                let draftRect = ScreenshotAnnotationCanvasRenderer.rect(draft, size: size)
                context.stroke(Path(draftRect), with: .color(.yellow), style: StrokeStyle(lineWidth: 2, dash: [6, 4]))
            }
            if showsInsertionPoint, let insertionPoint {
                ScreenshotAnnotationCanvasRenderer.drawTextCaret(insertionPoint, context: &context, size: size)
            }
            if let selection {
                ScreenshotAnnotationCanvasRenderer.drawSelection(selection, context: &context, size: size)
            }
        }
        .allowsHitTesting(false)
    }

    func dragGesture(size: CGSize) -> some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .local)
            .onChanged { value in
                if !canvasGestureActive {
                    canvasGestureActive = true
                    beginCanvasGesture(at: value.startLocation, size: size)
                }
                if movingElementID != nil, let moveStartPoint {
                    store.moveSelection(by: CGSize(
                        width: (value.location.x - moveStartPoint.x) / max(size.width, 1),
                        height: (value.location.y - moveStartPoint.y) / max(size.height, 1)
                    ))
                    return
                }
                guard dragStart != nil else { return }
                let current = normalized(value.location, size: size)
                dragEnd = current
                if store.selectedTool == .freehand, dragPoints.count < 2_000 {
                    dragPoints.append(current)
                }
            }
            .onEnded { value in
                endCanvasGesture(at: value.location, size: size)
            }
    }

    private func beginCanvasGesture(at location: CGPoint, size: CGSize) {
        if let id = ScreenshotAnnotationGeometry.hitTest(store.operations, at: location, canvasSize: size),
           let operation = store.operations.first(where: { $0.id == id }),
           case .text = operation {
            let now = Date()
            if let previous = lastTextPress, previous.id == id, now.timeIntervalSince(previous.time) < 0.45 {
                lastTextPress = nil
                store.beginTextEditing(id)
                return
            }
            lastTextPress = (id: id, time: now)
        } else {
            lastTextPress = nil
        }
        // A focused selection box stays directly draggable, whatever tool is
        // active, so a freshly added text can be repositioned without switching.
        if let selected = store.selectedOperation,
           selectionBox(of: selected, size: size).contains(location),
           store.beginMove(selected.id) {
            movingElementID = selected.id
            moveStartPoint = location
            return
        }
        if store.selectedTool == .select {
            guard let id = ScreenshotAnnotationGeometry.hitTest(
                store.operations,
                at: location,
                canvasSize: size
            ) else {
                store.select(nil)
                return
            }
            guard store.beginMove(id) else { return }
            movingElementID = id
            moveStartPoint = location
            return
        }
        let start = normalized(location, size: size)
        dragStart = start
        dragEnd = start
        dragPoints = [start]
    }

    private func selectionBox(of operation: ScreenshotEditOperation, size: CGSize) -> CGRect {
        ScreenshotAnnotationGeometry.bounds(of: operation, canvasSize: size)
            .insetBy(dx: -6, dy: -6)
            .intersection(CGRect(origin: .zero, size: size))
    }

    private func endCanvasGesture(at location: CGPoint, size: CGSize) {
        defer {
            canvasGestureActive = false
            movingElementID = nil
            moveStartPoint = nil
            dragStart = nil
            dragEnd = nil
            dragPoints = []
        }
        if movingElementID != nil {
            store.endMove()
            return
        }
        guard let start = dragStart else { return }
        let end = normalized(location, size: size)
        if store.selectedTool == .text {
            // A click places the caret; the toolbar field then adds the text there.
            store.setTextInsertionPoint(end)
            focusTextEntry()
            return
        }
        // About five display points, however large the scrolling canvas is.
        let minimumExtent = CGSize(width: min(0.005, 5 / max(size.width, 1)),
                                   height: min(0.005, 5 / max(size.height, 1)))
        store.commitDrag(from: start, to: end, points: dragPoints + [end], minimumExtent: minimumExtent)
    }
}
