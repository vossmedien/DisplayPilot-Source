import CoreGraphics
import Foundation

enum InputEventTapKind: String, Codable, CaseIterable, Sendable {
    case windowSwitcher, screenshot, mediaKeys, dragSnap, finderCutPaste, sequentialPaste, clipboardCopyIntent
}

struct InputEventTapCounters: Codable, Equatable, Sendable {
    var registrations: UInt64 = 0
    var stops: UInt64 = 0
    var callbacks: UInt64 = 0
    var timeoutDisables: UInt64 = 0
    var userInputDisables: UInt64 = 0
    var recoveryAttempts: UInt64 = 0
    var callbacksOver10Milliseconds: UInt64 = 0
    var maximumCallbackMicroseconds: UInt64 = 0
}

struct InputKeyEventCounters: Codable, Equatable, Sendable {
    var initialKeyDowns: UInt64 = 0
    var repeatedKeyDowns: UInt64 = 0
    var keyUps: UInt64 = 0
    var forwardedInitialKeyDowns: UInt64 = 0
    var forwardedRepeatedKeyDowns: UInt64 = 0
    var forwardedKeyUps: UInt64 = 0
    var keyDownsFromThisProcess: UInt64 = 0
    var keyDownsFromAnotherProcess: UInt64 = 0
    var keyDownsWithUnspecifiedProcess: UInt64 = 0
}

struct InputKeyEventObservation: Sendable {
    enum Origin: Equatable, Sendable { case thisProcess, anotherProcess, unspecified }
    let isKeyUp: Bool
    let isRepeat: Bool
    let forwarded: Bool
    let origin: Origin

    // This adapter deliberately never reads characters, keycodes or modifiers.
    static func read(type: CGEventType, event: CGEvent, forwarded: Bool) -> Self? {
        guard type == .keyDown || type == .keyUp else { return nil }
        let process = event.getIntegerValueField(.eventSourceUnixProcessID)
        let origin: Origin = process == Int64(ProcessInfo.processInfo.processIdentifier)
            ? .thisProcess : (process > 0 ? .anotherProcess : .unspecified)
        return Self(
            isKeyUp: type == .keyUp,
            isRepeat: type == .keyDown && event.getIntegerValueField(.keyboardEventAutorepeat) != 0,
            forwarded: forwarded,
            origin: origin
        )
    }
}

struct InputEventDiagnosticsSnapshot: Codable, Equatable, Sendable {
    var schemaVersion = 1
    let startedAt: Date
    var capturedAt: Date
    var checkpoint: String
    let build: String
    let sourceCommit: String
    // Counts are observations at one existing tap, not physical keystroke counts.
    var keyboardObservationPoint = "windowSwitcherSessionTap"
    var keyboard = InputKeyEventCounters()
    var taps: [String: InputEventTapCounters] = [:]
}

/// One process-local accumulator, owned by the existing local health store.
/// Callbacks only update fixed counters. No events, event sequences or PIDs are retained.
final class InputEventDiagnostics: @unchecked Sendable {
    private let lock = NSLock()
    private let persistenceQueue = DispatchQueue(label: "de.vossmedien.DisplayPilot.input-diagnostics", qos: .utility)
    private var current: InputEventDiagnosticsSnapshot?
    private var persistence: InputEventDiagnosticsPersistence?
    private var lastFailureCheckpoint: UInt64?
    private var ended = false

    func beginSession(build: String, sourceCommit: String, directory: URL? = nil, now: Date = Date()) {
        let initial = InputEventDiagnosticsSnapshot(
            startedAt: now, capturedAt: now, checkpoint: "started",
            build: build, sourceCommit: sourceCommit
        )
        let storage = directory.map(InputEventDiagnosticsPersistence.init(directory:))
        let didBegin = lock.withLock {
            guard current == nil else { return false }
            current = initial
            persistence = storage
            return true
        }
        guard didBegin else { return }
        persistenceQueue.sync { storage?.startSession(initial) }
    }

    func snapshot(now: Date = Date()) -> InputEventDiagnosticsSnapshot? {
        lock.withLock {
            guard var value = current else { return nil }
            if !ended { value.capturedAt = now }
            return value
        }
    }

    func recordRegistration(_ tap: InputEventTapKind) {
        updateTap(tap) { $0.registrations.saturatingIncrement() }
    }

    func recordStop(_ tap: InputEventTapKind) {
        updateTap(tap) { $0.stops.saturatingIncrement() }
    }

    func recordRecoveryAttempt(_ tap: InputEventTapKind) {
        updateTap(tap) { $0.recoveryAttempts.saturatingIncrement() }
    }

    func recordCallback(
        _ tap: InputEventTapKind,
        type: CGEventType,
        startedAt: UInt64,
        keyboard: InputKeyEventObservation? = nil,
        endedAt: UInt64 = DispatchTime.now().uptimeNanoseconds
    ) {
        let elapsed = endedAt >= startedAt ? endedAt - startedAt : 0
        lock.withLock {
            guard current != nil, !ended else { return }
            var counters = current!.taps[tap.rawValue, default: InputEventTapCounters()]
            counters.callbacks.saturatingIncrement()
            counters.maximumCallbackMicroseconds = max(counters.maximumCallbackMicroseconds, elapsed / 1_000)
            if elapsed >= 10_000_000 { counters.callbacksOver10Milliseconds.saturatingIncrement() }
            if type == .tapDisabledByTimeout { counters.timeoutDisables.saturatingIncrement() }
            if type == .tapDisabledByUserInput { counters.userInputDisables.saturatingIncrement() }
            current!.taps[tap.rawValue] = counters
            // Other taps see the same stream; never add their key observations again.
            if tap == .windowSwitcher, let keyboard { recordKeyboard(keyboard) }
            if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
                enqueueFailureCheckpoint(now: endedAt)
            }
        }
    }

    /// Drains earlier failure writes before returning, so ordinary Quit keeps its evidence.
    func finishSession(now: Date = Date()) {
        let value = lock.withLock { () -> InputEventDiagnosticsSnapshot? in
            guard current != nil, !ended else { return nil }
            ended = true
            current!.capturedAt = now
            current!.checkpoint = "terminated"
            return current
        }
        guard let value else { return }
        persistenceQueue.sync { persistence?.write(value) }
    }

    private func updateTap(_ tap: InputEventTapKind, update: (inout InputEventTapCounters) -> Void) {
        lock.withLock {
            guard current != nil, !ended else { return }
            var counters = current!.taps[tap.rawValue, default: InputEventTapCounters()]
            update(&counters)
            current!.taps[tap.rawValue] = counters
        }
    }

    // Called only with lock held. The queue receives a value, never a live event.
    private func enqueueFailureCheckpoint(now: UInt64) {
        if let previous = lastFailureCheckpoint, now >= previous, now - previous < 5_000_000_000 { return }
        guard var value = current, let persistence else { return }
        lastFailureCheckpoint = now
        value.capturedAt = Date()
        value.checkpoint = "tap-disabled"
        let checkpoint = value
        persistenceQueue.async { persistence.write(checkpoint) }
    }

    private func recordKeyboard(_ observation: InputKeyEventObservation) {
        if observation.isKeyUp {
            current!.keyboard.keyUps.saturatingIncrement()
            if observation.forwarded { current!.keyboard.forwardedKeyUps.saturatingIncrement() }
            return
        }
        if observation.isRepeat {
            current!.keyboard.repeatedKeyDowns.saturatingIncrement()
            if observation.forwarded { current!.keyboard.forwardedRepeatedKeyDowns.saturatingIncrement() }
        } else {
            current!.keyboard.initialKeyDowns.saturatingIncrement()
            if observation.forwarded { current!.keyboard.forwardedInitialKeyDowns.saturatingIncrement() }
        }
        switch observation.origin {
        case .thisProcess: current!.keyboard.keyDownsFromThisProcess.saturatingIncrement()
        case .anotherProcess: current!.keyboard.keyDownsFromAnotherProcess.saturatingIncrement()
        case .unspecified: current!.keyboard.keyDownsWithUnspecifiedProcess.saturatingIncrement()
        }
    }
}

private extension UInt64 {
    mutating func saturatingIncrement() { if self != .max { self += 1 } }
}
