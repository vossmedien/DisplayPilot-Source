import CoreGraphics
import Foundation

@MainActor
final class ClipboardCopyIntentMonitor {
    private let sourceResolver: any ClipboardSourceResolving
    private let diagnostics: InputEventDiagnostics
    private let handler: @Sendable (ClipboardCopyIntent) async -> Void
    private var observer: InputEventTapWorker?
    private var generation = UUID()
    private var intentTask: Task<Void, Never>?

    init(
        sourceResolver: any ClipboardSourceResolving,
        diagnostics: InputEventDiagnostics = LocalHealthMetricsStore.shared.inputEvents,
        handler: @escaping @Sendable (ClipboardCopyIntent) async -> Void
    ) {
        self.sourceResolver = sourceResolver
        self.diagnostics = diagnostics
        self.handler = handler
    }

    var isRunning: Bool { observer != nil }

    func start() {
        guard !isRunning else { return }
        generation = UUID()
        let generation = generation
        let diagnostics = diagnostics
        let observer = InputEventTapWorker(
            eventsOfInterest: CGEventMask(1 << CGEventType.keyDown.rawValue),
            diagnostics: diagnostics,
            kind: .clipboardCopyIntent,
            mode: .passiveListener
        ) { [weak self] type, event in
            let startedAt = DispatchTime.now().uptimeNanoseconds
            defer { diagnostics.recordCallback(.clipboardCopyIntent, type: type, startedAt: startedAt) }
            if let observation = Self.copyKeyObservation(type: type, event: event) {
                Task { @MainActor [weak self] in
                    self?.handle(observation, generation: generation)
                }
            }
            // A listen-only tap cannot suppress, replace or repost input. No
            // NSEvent conversion or AppKit work occurs on the callback path.
            return nil
        }
        guard observer.start() else { return } // Adaptive pasteboard polling remains available.
        self.observer = observer
    }

    func stop() {
        generation = UUID()
        intentTask?.cancel()
        intentTask = nil
        observer?.stop()
        observer = nil
    }

    private func handle(_ observation: CopyKeyObservation, generation: UUID) {
        guard self.generation == generation, isRunning else { return }
        intentTask?.cancel()
        intentTask = Task { @MainActor [weak self, sourceResolver, handler] in
            let source = await sourceResolver.source(
                processIdentifier: observation.targetProcessIdentifier,
                confidence: .inferred
            )
            guard !Task.isCancelled, self?.generation == generation, self?.isRunning == true else { return }
            await handler(ClipboardCopyIntent(
                operation: observation.operation,
                source: source,
                occurredAt: observation.occurredAt,
                targetProcessIdentifier: observation.targetProcessIdentifier,
                allowsCutConfirmation: observation.allowsCutConfirmation
            ))
        }
    }

    struct CopyKeyObservation: Equatable, Sendable {
        let operation: ClipboardCopyIntent.Operation
        let targetProcessIdentifier: Int32
        let occurredAt: Date
        let allowsCutConfirmation: Bool
    }

    nonisolated static func copyKeyObservation(
        type: CGEventType,
        event: CGEvent,
        now: () -> Date = { Date() }
    ) -> CopyKeyObservation? {
        guard type == .keyDown,
              event.flags.contains(.maskCommand),
              let keyCode = UInt16(exactly: event.getIntegerValueField(.keyboardEventKeycode)),
              let operation = operation(for: keyCode),
              let target = targetProcessIdentifier(for: event)
        else { return nil }
        return CopyKeyObservation(
            operation: operation,
            targetProcessIdentifier: target,
            occurredAt: now(),
            allowsCutConfirmation: operation == .cut && isExactPhysicalCut(event)
        )
    }

    nonisolated static func isExactPhysicalCut(_ event: CGEvent) -> Bool {
        let disallowed: CGEventFlags = [
            .maskAlternate, .maskControl, .maskSecondaryFn, .maskShift
        ]
        return event.flags.contains(.maskCommand)
            && event.flags.intersection(disallowed).isEmpty
            && event.getIntegerValueField(.keyboardEventAutorepeat) == 0
            && event.getIntegerValueField(.eventSourceUserData) == 0
    }

    nonisolated static func targetProcessIdentifier(for event: CGEvent) -> Int32? {
        // The annotated session tap identifies the receiving process, including
        // our own app. Missing OS attribution falls back to pasteboard polling;
        // never associate a delayed event with a newly foregrounded application.
        let rawValue = event.getIntegerValueField(.eventTargetUnixProcessID)
        guard rawValue > 0 else { return nil }
        return Int32(exactly: rawValue)
    }

    nonisolated static func operation(for keyCode: UInt16) -> ClipboardCopyIntent.Operation? {
        let layout = KeyboardLayoutCharacterTranslator.shared
        return switch keyCode {
        case layout.commandKeyCode(for: "c", ansi: 8): .copy
        case layout.commandKeyCode(for: "x", ansi: 7): .cut
        default: nil
        }
    }
}
