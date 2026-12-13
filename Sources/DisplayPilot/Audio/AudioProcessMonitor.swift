import AppKit
import CoreAudio
import Darwin
import Foundation

/// Reports which apps are Core Audio clients and which of them are playing.
/// Event-driven: listens for process-list changes and per-process output
/// state, coalesces bursts and never polls while idle.
@MainActor
final class AudioProcessMonitor {
    var onChange: (([AudioSourceApp]) -> Void)?
    private(set) var apps: [AudioSourceApp] = []

    private let queue = DispatchQueue(label: "de.vossmedien.DisplayPilot.audio-process-monitor", qos: .utility)
    private var listObserver: AudioObjectPropertyListenerBlock?
    private var outputObservers: [AudioObjectID: AudioObjectPropertyListenerBlock] = [:]
    private var workspaceObservers: [NSObjectProtocol] = []
    private var refreshTask: Task<Void, Never>?
    private var generation = 0

    var isRunning: Bool { listObserver != nil }

    func start() {
        guard listObserver == nil else { return }
        generation += 1
        let generation = generation
        let listener: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            Task { @MainActor [weak self] in
                guard let self, self.generation == generation else { return }
                scheduleRefresh()
            }
        }
        var address = Self.address(kAudioHardwarePropertyProcessObjectList)
        if AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &address, queue, listener) == noErr {
            listObserver = listener
        }
        for notification in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification] {
            workspaceObservers.append(NSWorkspace.shared.notificationCenter.addObserver(
                forName: notification, object: nil, queue: .main
            ) { [weak self] _ in
                Task { @MainActor [weak self] in
                    guard let self, self.generation == generation else { return }
                    scheduleRefresh()
                }
            })
        }
        scheduleRefresh(immediately: true)
    }

    func stop() {
        generation += 1
        refreshTask?.cancel()
        refreshTask = nil
        if let listObserver {
            var address = Self.address(kAudioHardwarePropertyProcessObjectList)
            AudioObjectRemovePropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &address, queue, listObserver)
        }
        listObserver = nil
        for (objectID, observer) in outputObservers {
            var address = Self.address(kAudioProcessPropertyIsRunningOutput)
            AudioObjectRemovePropertyListenerBlock(objectID, &address, queue, observer)
        }
        outputObservers = [:]
        workspaceObservers.forEach(NSWorkspace.shared.notificationCenter.removeObserver)
        workspaceObservers = []
    }

    func scheduleRefresh(immediately: Bool = false) {
        guard isRunning else { return }
        refreshTask?.cancel()
        refreshTask = Task { @MainActor [weak self, queue, generation] in
            if !immediately { try? await Task.sleep(for: .milliseconds(120)) }
            guard !Task.isCancelled else { return }
            let initial = await withCheckedContinuation { continuation in
                queue.async { continuation.resume(returning: Self.readProcesses()) }
            }
            guard let self, !Task.isCancelled, self.generation == generation else { return }
            observeOutputState(of: initial.map(\.objectID))
            // Close the read/subscribe race: output may have started between
            // discovery and installing its listener, without any later event.
            let processes = await withCheckedContinuation { continuation in
                queue.async { continuation.resume(returning: Self.readProcesses()) }
            }
            guard !Task.isCancelled, self.generation == generation else { return }
            let grouped = AudioSourceGrouping.group(
                processes,
                ownProcessIdentifier: ProcessInfo.processInfo.processIdentifier,
                identity: Self.identity(for:)
            )
            refreshTask = nil
            guard grouped != apps else { return }
            apps = grouped
            onChange?(grouped)
        }
    }

    private func observeOutputState(of objectIDs: [AudioObjectID]) {
        let current = Set(objectIDs)
        for objectID in outputObservers.keys where !current.contains(objectID) {
            if let observer = outputObservers.removeValue(forKey: objectID) {
                var address = Self.address(kAudioProcessPropertyIsRunningOutput)
                AudioObjectRemovePropertyListenerBlock(objectID, &address, queue, observer)
            }
        }
        let generation = generation
        for objectID in objectIDs where outputObservers[objectID] == nil {
            let listener: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
                Task { @MainActor [weak self] in
                    guard let self, self.generation == generation else { return }
                    scheduleRefresh()
                }
            }
            var address = Self.address(kAudioProcessPropertyIsRunningOutput)
            if AudioObjectAddPropertyListenerBlock(objectID, &address, queue, listener) == noErr {
                outputObservers[objectID] = listener
            }
        }
    }

    private static func identity(for processIdentifier: pid_t) -> AudioAppIdentity? {
        guard let app = NSRunningApplication(processIdentifier: processIdentifier),
              let bundleIdentifier = app.bundleIdentifier,
              app.bundleURL?.pathExtension == "app"
        else { return nil }
        return AudioAppIdentity(
            bundleIdentifier: bundleIdentifier,
            name: app.localizedName ?? bundleIdentifier,
            isRegularApp: app.activationPolicy == .regular
        )
    }

    nonisolated static func readProcesses() -> [AudioClientProcess] {
        var address = address(kAudioHardwarePropertyProcessObjectList)
        var size: UInt32 = 0
        let system = AudioObjectID(kAudioObjectSystemObject)
        guard AudioObjectGetPropertyDataSize(system, &address, 0, nil, &size) == noErr, size > 0 else { return [] }
        var ids = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(system, &address, 0, nil, &size, &ids) == noErr else { return [] }
        return ids.compactMap { objectID in
            guard let pid: pid_t = value(objectID, kAudioProcessPropertyPID), pid > 0 else { return nil }
            let running: UInt32 = value(objectID, kAudioProcessPropertyIsRunningOutput) ?? 0
            let owner = responsibleProcess(for: pid)
            return AudioClientProcess(
                objectID: objectID,
                processIdentifier: pid,
                responsibleProcessIdentifier: owner,
                isRunningOutput: running != 0,
                resolvedIdentity: AudioAppIdentityResolver.resolve(processIdentifier: pid, responsibleProcessIdentifier: owner)
            )
        }
    }

    private nonisolated static func value<T>(_ objectID: AudioObjectID, _ selector: AudioObjectPropertySelector) -> T? {
        var address = address(selector)
        var size = UInt32(MemoryLayout<T>.size)
        let pointer = UnsafeMutableRawPointer.allocate(byteCount: MemoryLayout<T>.size, alignment: MemoryLayout<T>.alignment)
        defer { pointer.deallocate() }
        guard AudioObjectGetPropertyData(objectID, &address, 0, nil, &size, pointer) == noErr else { return nil }
        return pointer.load(as: T.self)
    }

    private typealias ResponsibilityFunction = @convention(c) (pid_t) -> pid_t
    /// libsystem's responsibility lookup maps XPC/helper processes (WebKit GPU,
    /// browser renderers) to the app the user sees. Absent: the process itself.
    private nonisolated static let responsibility: ResponsibilityFunction? = {
        guard let symbol = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "responsibility_get_pid_responsible_for_pid")
        else { return nil }
        return unsafeBitCast(symbol, to: ResponsibilityFunction.self)
    }()

    private nonisolated static func responsibleProcess(for pid: pid_t) -> pid_t {
        let owner = responsibility?(pid) ?? -1
        return owner > 0 ? owner : pid
    }

    nonisolated static func address(_ selector: AudioObjectPropertySelector) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
    }
}
