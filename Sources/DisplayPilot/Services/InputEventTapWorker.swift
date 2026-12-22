import CoreGraphics
import Foundation

/// Keeps input callbacks independent of the app's main run loop.
/// The handler must never wait for MainActor work without a short upper bound.
final class InputEventTapWorker: @unchecked Sendable {
    enum Mode: Sendable { case activeFilter, passiveListener }

    private let eventsOfInterest: CGEventMask
    private let mode: Mode
    private let placement: CGEventTapPlacement
    private let diagnostics: InputEventDiagnostics
    private let kind: InputEventTapKind
    private let handler: @Sendable (CGEventType, CGEvent) -> Unmanaged<CGEvent>?
    // Only start/stop mutate this reference; a context owns its worker lifetime.
    private var context: Context?

    init(
        eventsOfInterest: CGEventMask,
        diagnostics: InputEventDiagnostics,
        kind: InputEventTapKind,
        mode: Mode = .activeFilter,
        placement: CGEventTapPlacement? = nil,
        handler: @escaping @Sendable (CGEventType, CGEvent) -> Unmanaged<CGEvent>?
    ) {
        self.eventsOfInterest = eventsOfInterest
        self.mode = mode
        self.placement = placement ?? (mode == .passiveListener ? .tailAppendEventTap : .headInsertEventTap)
        self.diagnostics = diagnostics
        self.kind = kind
        self.handler = handler
    }

    deinit {
        context?.requestStop()
    }

    @MainActor
    var health: (eventTapCreated: Bool, runLoopSourceAttached: Bool, eventTapEnabled: Bool) {
        context?.health ?? (false, false, false)
    }

    @MainActor
    func start() -> Bool {
        if let context, context.isRunning { return true }
        stop()

        let context = Context(
            eventsOfInterest: eventsOfInterest,
            mode: mode,
            placement: placement,
            diagnostics: diagnostics,
            kind: kind,
            handler: handler
        )
        self.context = context
        let thread = Thread { context.run() }
        thread.name = "de.vossmedien.DisplayPilot.\(kind.rawValue)-tap"
        thread.qualityOfService = .userInteractive
        thread.start()

        if context.waitUntilStarted() { return true }
        context.waitUntilFinished()
        self.context = nil
        return false
    }

    @MainActor
    func stop() {
        guard let context else { return }
        context.requestStop()
        context.waitUntilFinished()
        self.context = nil
    }

    /// Every start gets a fresh context, so an old callback cannot reach a new tap.
    private final class Context: @unchecked Sendable {
        private let eventsOfInterest: CGEventMask
        private let mode: Mode
        private let placement: CGEventTapPlacement
        private let diagnostics: InputEventDiagnostics
        private let kind: InputEventTapKind
        private let handler: @Sendable (CGEventType, CGEvent) -> Unmanaged<CGEvent>?
        private let condition = NSCondition()
        private var startResult: Bool?
        private var finished = false
        private var stopRequested = false
        private var runLoop: CFRunLoop?
        // Confined to the worker, including creation, recovery and invalidation.
        private var eventTap: CFMachPort?
        // A retained, condition-protected reference for read-only OS health queries.
        private var healthTap: CFMachPort?

        init(
            eventsOfInterest: CGEventMask,
            mode: Mode,
            placement: CGEventTapPlacement,
            diagnostics: InputEventDiagnostics,
            kind: InputEventTapKind,
            handler: @escaping @Sendable (CGEventType, CGEvent) -> Unmanaged<CGEvent>?
        ) {
            self.eventsOfInterest = eventsOfInterest
            self.mode = mode
            self.placement = placement
            self.diagnostics = diagnostics
            self.kind = kind
            self.handler = handler
        }

        var isRunning: Bool {
            condition.lock()
            defer { condition.unlock() }
            return startResult == true && !stopRequested && !finished
        }

        var health: (eventTapCreated: Bool, runLoopSourceAttached: Bool, eventTapEnabled: Bool) {
            condition.lock()
            let tap = healthTap
            let attached = startResult == true && !stopRequested && !finished
            condition.unlock()
            guard let tap, CFMachPortIsValid(tap) else { return (false, false, false) }
            return (true, attached, attached && CGEvent.tapIsEnabled(tap: tap))
        }

        func waitUntilStarted() -> Bool {
            condition.lock()
            defer { condition.unlock() }
            while startResult == nil { condition.wait() }
            return startResult == true && !finished
        }

        func waitUntilFinished() {
            condition.lock()
            defer { condition.unlock() }
            while !finished { condition.wait() }
        }

        func requestStop() {
            condition.lock()
            stopRequested = true
            let loop = runLoop
            condition.unlock()
            guard let loop else { return }

            // Enqueue even if the worker has not entered CFRunLoopRun yet.
            // Calling CFRunLoopStop directly here could precede that first run.
            CFRunLoopPerformBlock(loop, CFRunLoopMode.commonModes.rawValue) {
                CFRunLoopStop(CFRunLoopGetCurrent())
            }
            CFRunLoopWakeUp(loop)
        }

        func run() {
            autoreleasepool { installAndRun() }
            condition.lock()
            runLoop = nil
            healthTap = nil
            finished = true
            condition.broadcast()
            condition.unlock()
        }

        private func installAndRun() {
            guard let tap = CGEvent.tapCreate(
                tap: mode == .passiveListener ? .cgAnnotatedSessionEventTap : .cgSessionEventTap,
                place: placement,
                options: mode == .passiveListener ? .listenOnly : .defaultTap,
                eventsOfInterest: eventsOfInterest,
                callback: Self.callback,
                userInfo: Unmanaged.passUnretained(self).toOpaque()
            ) else {
                publishStartup(success: false)
                return
            }
            guard let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0) else {
                CFMachPortInvalidate(tap)
                publishStartup(success: false)
                return
            }

            let loop = CFRunLoopGetCurrent()
            eventTap = tap
            CFRunLoopAddSource(loop, source, .commonModes)
            CGEvent.tapEnable(tap: tap, enable: true)
            diagnostics.recordRegistration(kind)
            publishStartup(success: true, loop: loop)
            CFRunLoopRun()

            CGEvent.tapEnable(tap: tap, enable: false)
            CFRunLoopRemoveSource(loop, source, .commonModes)
            CFRunLoopSourceInvalidate(source)
            CFMachPortInvalidate(tap)
            eventTap = nil
            diagnostics.recordStop(kind)
        }

        private func publishStartup(success: Bool, loop: CFRunLoop? = nil) {
            condition.lock()
            runLoop = loop
            healthTap = success ? eventTap : nil
            startResult = success
            let shouldStop = stopRequested
            condition.broadcast()
            condition.unlock()
            if shouldStop { requestStop() }
        }

        private func handle(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
            condition.lock()
            let shouldHandle = !stopRequested
            condition.unlock()
            guard shouldHandle else { return Unmanaged.passUnretained(event) }

            let result = handler(type, event)
            if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
                condition.lock()
                if !stopRequested, let eventTap {
                    CGEvent.tapEnable(tap: eventTap, enable: true)
                    diagnostics.recordRecoveryAttempt(kind)
                }
                condition.unlock()
            }
            return result
        }

        private static let callback: CGEventTapCallBack = { _, type, event, userInfo in
            guard let userInfo else { return Unmanaged.passUnretained(event) }
            let context = Unmanaged<Context>.fromOpaque(userInfo).takeUnretainedValue()
            return autoreleasepool { context.handle(type: type, event: event) }
        }
    }
}
