import CoreGraphics
import Foundation

protocol MenuBarMoveEventSequence: Sendable {
    func postCommandDown()
    func postMouseDown()
    func postDrag(at point: CGPoint) throws
    func postMouseUp()
    func postCommandUp()
}

protocol MenuBarMoveEventSequenceCreating: Sendable {
    func makeSequence(from source: CGPoint, to target: CGPoint) throws -> any MenuBarMoveEventSequence
}

protocol MenuBarMoveSleeping: Sendable {
    func sleep(for duration: Duration) async throws
}

struct MenuBarItemMoveService: MenuBarItemMoving {
    private let eventSequenceFactory: any MenuBarMoveEventSequenceCreating
    private let sleeper: any MenuBarMoveSleeping

    init(
        eventSequenceFactory: any MenuBarMoveEventSequenceCreating = CGMenuBarMoveEventSequenceFactory(),
        sleeper: any MenuBarMoveSleeping = TaskMenuBarMoveSleeper()
    ) {
        self.eventSequenceFactory = eventSequenceFactory
        self.sleeper = sleeper
    }

    func moveItem(from source: CGPoint, to target: CGPoint) async throws {
        let sequence = try eventSequenceFactory.makeSequence(from: source, to: target)
        let releaseState = MenuBarMoveReleaseState(sequence: sequence)

        try await withTaskCancellationHandler {
            defer { releaseState.release() }
            try Task.checkCancellation()
            guard releaseState.postCommandDown() else { throw CancellationError() }
            try await sleeper.sleep(for: .milliseconds(35))
            try Task.checkCancellation()
            guard releaseState.postMouseDown() else { throw CancellationError() }

            let steps = 14
            for step in 1...steps {
                try Task.checkCancellation()
                let progress = CGFloat(step) / CGFloat(steps)
                let point = CGPoint(
                    x: source.x + (target.x - source.x) * progress,
                    y: source.y + (target.y - source.y) * progress
                )
                try releaseState.postDrag(at: point)
                try await sleeper.sleep(for: .milliseconds(14))
            }
            releaseState.releaseMouse()
            try await sleeper.sleep(for: .milliseconds(30))
            releaseState.releaseCommand()
        } onCancel: {
            releaseState.release()
        }
    }
}

private final class MenuBarMoveReleaseState: @unchecked Sendable {
    private let sequence: any MenuBarMoveEventSequence
    private let lock = NSLock()
    private var commandIsDown = false
    private var mouseIsDown = false
    private var isReleased = false

    init(sequence: any MenuBarMoveEventSequence) {
        self.sequence = sequence
    }

    func postCommandDown() -> Bool {
        lock.withLock {
            guard !isReleased else { return false }
            sequence.postCommandDown()
            commandIsDown = true
            return true
        }
    }

    func postMouseDown() -> Bool {
        lock.withLock {
            guard !isReleased, commandIsDown else { return false }
            sequence.postMouseDown()
            mouseIsDown = true
            return true
        }
    }

    func postDrag(at point: CGPoint) throws {
        try lock.withLock {
            guard !isReleased, commandIsDown, mouseIsDown else { return }
            try sequence.postDrag(at: point)
        }
    }

    func release() {
        lock.withLock {
            guard !isReleased else { return }
            isReleased = true
            releaseMouseLocked()
            releaseCommandLocked()
        }
    }

    func releaseMouse() {
        lock.withLock { releaseMouseLocked() }
    }

    func releaseCommand() {
        lock.withLock {
            releaseCommandLocked()
            isReleased = true
        }
    }

    private func releaseMouseLocked() {
        guard mouseIsDown else { return }
        sequence.postMouseUp()
        mouseIsDown = false
    }

    private func releaseCommandLocked() {
        guard commandIsDown else { return }
        sequence.postCommandUp()
        commandIsDown = false
    }
}

struct CGMenuBarMoveEventSequenceFactory: MenuBarMoveEventSequenceCreating {
    func makeSequence(from source: CGPoint, to target: CGPoint) throws -> any MenuBarMoveEventSequence {
        try CGMenuBarMoveEventSequence(source: source, target: target)
    }
}

private final class CGMenuBarMoveEventSequence: MenuBarMoveEventSequence, @unchecked Sendable {
    private let commandDown: CGEvent
    private let mouseDown: CGEvent
    private let mouseUp: CGEvent
    private let commandUp: CGEvent

    init(source: CGPoint, target: CGPoint) throws {
        guard let commandDown = CGEvent(keyboardEventSource: nil, virtualKey: 55, keyDown: true),
              let mouseDown = CGEvent(
                  mouseEventSource: nil,
                  mouseType: .leftMouseDown,
                  mouseCursorPosition: source,
                  mouseButton: .left
              ),
              let mouseUp = CGEvent(
                  mouseEventSource: nil,
                  mouseType: .leftMouseUp,
                  mouseCursorPosition: target,
                  mouseButton: .left
              ),
              let commandUp = CGEvent(keyboardEventSource: nil, virtualKey: 55, keyDown: false)
        else { throw MenuBarControlError.eventCreationFailed }

        commandDown.flags = .maskCommand
        mouseDown.flags = .maskCommand
        mouseUp.flags = .maskCommand
        commandUp.flags = []
        self.commandDown = commandDown
        self.mouseDown = mouseDown
        self.mouseUp = mouseUp
        self.commandUp = commandUp
    }

    func postCommandDown() { commandDown.post(tap: .cghidEventTap) }
    func postMouseDown() { mouseDown.post(tap: .cghidEventTap) }

    func postDrag(at point: CGPoint) throws {
        guard let drag = CGEvent(
            mouseEventSource: nil,
            mouseType: .leftMouseDragged,
            mouseCursorPosition: point,
            mouseButton: .left
        ) else { throw MenuBarControlError.eventCreationFailed }
        drag.flags = .maskCommand
        drag.post(tap: .cghidEventTap)
    }

    func postMouseUp() { mouseUp.post(tap: .cghidEventTap) }
    func postCommandUp() { commandUp.post(tap: .cghidEventTap) }
}

struct TaskMenuBarMoveSleeper: MenuBarMoveSleeping {
    func sleep(for duration: Duration) async throws {
        try await Task.sleep(for: duration)
    }
}
