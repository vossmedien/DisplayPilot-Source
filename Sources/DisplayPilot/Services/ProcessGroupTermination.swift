import DisplayPilotPrivateBridge
import Foundation

final class ProcessGroupTermination: @unchecked Sendable {
    typealias Completion = @Sendable (Int32) -> Void

    private let processGroupID: Int32
    private let graceMilliseconds: UInt32
    private let lock = NSLock()
    private var completion: Completion?
    private var workItem: DispatchWorkItem?
    private var didStart = false
    private var didFinish = false

    init(processGroupID: Int32, graceMilliseconds: UInt32 = 500) {
        self.processGroupID = processGroupID
        self.graceMilliseconds = graceMilliseconds
    }

    func start(completion: @escaping Completion) {
        let accepted = lock.withLock { () -> Bool in
            guard !didStart, !didFinish else { return false }
            didStart = true
            self.completion = completion
            return true
        }
        guard accepted else { return }

        let workItem = DispatchWorkItem { [self] in
            let status = DPTerminateSpawnedProcessGroup(
                processGroupID,
                graceMilliseconds
            )
            finish(status)
        }
        lock.withLock { self.workItem = workItem }
        DispatchQueue.global(qos: .utility).async(execute: workItem)
    }

    private func finish(_ status: Int32) {
        let callback = lock.withLock { () -> Completion? in
            guard !didFinish else { return nil }
            didFinish = true
            workItem = nil
            defer { completion = nil }
            return completion
        }
        callback?(status)
    }
}
