import Foundation

struct WindowSwitcherProcessDescriptor: Hashable, Sendable {
    let processIdentifier: pid_t
    let bundleIdentifier: String?
    let launchDate: Date?

    fileprivate var signature: Signature {
        Signature(
            bundleIdentifier: bundleIdentifier?.lowercased(),
            launchDate: launchDate
        )
    }

    fileprivate struct Signature: Hashable {
        let bundleIdentifier: String?
        let launchDate: Date?
    }
}

final class WindowSwitcherProcessGenerationRegistry: @unchecked Sendable {
    static let shared = WindowSwitcherProcessGenerationRegistry()

    private struct Record {
        var signature: WindowSwitcherProcessDescriptor.Signature
        let generation: UInt64
    }

    private let lock = NSLock()
    private var records: [pid_t: Record] = [:]
    private var nextGeneration: UInt64 = 1

    func generations(
        for descriptors: [WindowSwitcherProcessDescriptor]
    ) -> [pid_t: UInt64] {
        lock.lock()
        defer { lock.unlock() }

        // Index passes can be partial and run concurrently. Only the explicit
        // termination path may retire a process identity.
        var result: [pid_t: UInt64] = [:]
        for descriptor in descriptors where descriptor.processIdentifier > 0 {
            result[descriptor.processIdentifier] = generationLocked(for: descriptor)
        }
        return result
    }

    func generation(for descriptor: WindowSwitcherProcessDescriptor) -> UInt64 {
        lock.lock()
        defer { lock.unlock() }
        return generationLocked(for: descriptor)
    }

    func matches(
        descriptor: WindowSwitcherProcessDescriptor,
        generation: UInt64
    ) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        guard let record = records[descriptor.processIdentifier],
              record.generation == generation
        else { return false }
        return signaturesMatch(record.signature, descriptor.signature)
    }

    func retire(processIdentifier: pid_t) {
        lock.lock()
        records.removeValue(forKey: processIdentifier)
        lock.unlock()
    }

    private func generationLocked(
        for descriptor: WindowSwitcherProcessDescriptor
    ) -> UInt64 {
        if var record = records[descriptor.processIdentifier],
           signaturesMatch(record.signature, descriptor.signature) {
            if record.signature.launchDate == nil,
               descriptor.signature.launchDate != nil {
                record.signature = descriptor.signature
                records[descriptor.processIdentifier] = record
            }
            return record.generation
        }

        let generation = nextGeneration
        nextGeneration &+= 1
        if nextGeneration == 0 { nextGeneration = 1 }
        records[descriptor.processIdentifier] = Record(
            signature: descriptor.signature,
            generation: generation
        )
        return generation
    }


    private func signaturesMatch(
        _ first: WindowSwitcherProcessDescriptor.Signature,
        _ second: WindowSwitcherProcessDescriptor.Signature
    ) -> Bool {
        guard first.bundleIdentifier == second.bundleIdentifier else { return false }
        guard let firstDate = first.launchDate,
              let secondDate = second.launchDate
        else {
            return true
        }
        return abs(firstDate.timeIntervalSince(secondDate)) < 0.001
    }
}
