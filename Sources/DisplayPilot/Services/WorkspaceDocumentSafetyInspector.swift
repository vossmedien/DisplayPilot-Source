import ApplicationServices
import Foundation

enum WorkspaceDocumentSafetyInspection: Equatable, Sendable {
    case saved
    case unsaved
    case unavailable
}

protocol WorkspaceApplicationDocumentInspecting: Sendable {
    func inspect(processIdentifier: pid_t) -> WorkspaceDocumentSafetyInspection
}

struct WorkspaceAXDocumentInspector: WorkspaceApplicationDocumentInspecting {
    func inspect(processIdentifier: pid_t) -> WorkspaceDocumentSafetyInspection {
        guard AXIsProcessTrusted() else { return .unavailable }
        let application = AXUIElementCreateApplication(processIdentifier)
        var rawWindows: CFTypeRef?
        let status = AXUIElementCopyAttributeValue(
            application,
            kAXWindowsAttribute as CFString,
            &rawWindows
        )
        guard status == .success, let windows = rawWindows as? [AXUIElement] else {
            return .unavailable
        }
        let editedStates: [Bool?] = windows.map { window in
            var rawEdited: CFTypeRef?
            let editedStatus = AXUIElementCopyAttributeValue(
                window,
                kAXEditedAttribute as CFString,
                &rawEdited
            )
            guard editedStatus == .success else { return nil }
            return rawEdited as? Bool
        }
        return WorkspaceQuitSafetyPolicy.inspection(editedStates: editedStates)
    }
}

actor WorkspaceDocumentSafetyGate {
    fileprivate enum RaceResult: Sendable {
        case inspected(WorkspaceDocumentSafetyInspection)
        case timedOut
    }

    private let inspector: any WorkspaceApplicationDocumentInspecting
    private let timeout: TimeInterval
    private let inspectionQueue = DispatchQueue(
        label: "de.displaypilot.workspace-document-safety",
        qos: .userInitiated
    )
    private var nextGeneration: UInt64 = 0
    private var activeGeneration: UInt64?

    init(
        inspector: any WorkspaceApplicationDocumentInspecting,
        timeout: TimeInterval
    ) {
        self.inspector = inspector
        self.timeout = max(timeout, 0.01)
    }

    func inspect(processIdentifier: pid_t) async -> WorkspaceDocumentSafetyInspection {
        guard activeGeneration == nil else { return .unavailable }
        nextGeneration &+= 1
        let generation = nextGeneration
        activeGeneration = generation
        let race = await runInspection(
            processIdentifier: processIdentifier,
            generation: generation
        )
        switch race {
        case .inspected(let result):
            finishInspection(generation: generation)
            return result
        case .timedOut:
            return .unavailable
        }
    }

    private func runInspection(
        processIdentifier: pid_t,
        generation: UInt64
    ) async -> RaceResult {
        await withCheckedContinuation { continuation in
            let resolver = WorkspaceInspectionResolver(continuation: continuation)
            let inspector = self.inspector
            inspectionQueue.async {
                let result = inspector.inspect(processIdentifier: processIdentifier)
                resolver.resolve(.inspected(result))
                Task {
                    await self.inspectionFinished(generation: generation)
                }
            }
            DispatchQueue.global(qos: .userInitiated).asyncAfter(deadline: .now() + timeout) {
                resolver.resolve(.timedOut)
            }
        }
    }

    private func inspectionFinished(generation: UInt64) {
        finishInspection(generation: generation)
    }

    private func finishInspection(generation: UInt64) {
        guard activeGeneration == generation else { return }
        activeGeneration = nil
    }
}

private final class WorkspaceInspectionResolver: @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: CheckedContinuation<WorkspaceDocumentSafetyGate.RaceResult, Never>?

    init(continuation: CheckedContinuation<WorkspaceDocumentSafetyGate.RaceResult, Never>) {
        self.continuation = continuation
    }

    func resolve(_ result: WorkspaceDocumentSafetyGate.RaceResult) {
        lock.lock()
        let continuation = self.continuation
        self.continuation = nil
        lock.unlock()
        continuation?.resume(returning: result)
    }
}
