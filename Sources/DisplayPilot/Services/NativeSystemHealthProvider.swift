import Combine
import Foundation
import IOKit.ps
import Network

private func displayPilotPowerSourceDidChange(_ context: UnsafeMutableRawPointer?) {
    guard let context else { return }
    let provider = Unmanaged<NativeSystemHealthProvider>.fromOpaque(context).takeUnretainedValue()
    Task { @MainActor in provider.refreshPowerState() }
}

@MainActor
final class NativeSystemHealthProvider: SystemHealthProviding {
    private var demand: SystemHealthDemand = []
    private var onUpdate: (@MainActor (SystemHealthSnapshot) -> Void)?
    private var snapshot = SystemHealthSnapshot()
    private var cancellables: Set<AnyCancellable> = []
    private var memoryPressureSource: DispatchSourceMemoryPressure?
    private var networkMonitor: NWPathMonitor?
    private var powerRunLoopSource: CFRunLoopSource?
    private var storageTimer: Timer?

    func start(
        demand: SystemHealthDemand,
        onUpdate: @escaping @MainActor (SystemHealthSnapshot) -> Void
    ) {
        guard !demand.isEmpty else {
            stop()
            return
        }
        if self.demand == demand, self.onUpdate != nil {
            self.onUpdate = onUpdate
            onUpdate(snapshot)
            return
        }
        stopResources()
        self.demand = demand
        self.onUpdate = onUpdate
        snapshot = SystemHealthSnapshot()

        if demand.contains(.power) { startPowerObservation() }
        if demand.contains(.thermal) { startThermalObservation() }
        if demand.contains(.memory) { startMemoryPressureObservation() }
        if demand.contains(.storage) { startStorageObservation() }
        if demand.contains(.network) { startNetworkObservation() }
        publish(force: true)
    }

    func stop() {
        stopResources()
        demand = []
        onUpdate = nil
        snapshot = SystemHealthSnapshot()
    }

    private func stopResources() {
        cancellables.removeAll()
        memoryPressureSource?.cancel()
        memoryPressureSource = nil
        networkMonitor?.cancel()
        networkMonitor = nil
        storageTimer?.invalidate()
        storageTimer = nil
        if let powerRunLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), powerRunLoopSource, .commonModes)
            self.powerRunLoopSource = nil
        }
    }

    private func startPowerObservation() {
        refreshPowerState()
        guard let retainedSource = IOPSNotificationCreateRunLoopSource(
            displayPilotPowerSourceDidChange,
            Unmanaged.passUnretained(self).toOpaque()
        ) else { return }
        let source = retainedSource.takeRetainedValue()
        powerRunLoopSource = source
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
    }

    func refreshPowerState() {
        guard demand.contains(.power) else { return }
        let fallbackSource = AutomationSystemStateProvider.currentPowerSource()
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let sources = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef]
        else {
            update { $0.powerSource = fallbackSource }
            return
        }
        var batteryLevel: Double?
        var source: AutomationPowerSource?
        for powerSource in sources {
            guard let description = IOPSGetPowerSourceDescription(info, powerSource)?.takeUnretainedValue()
                    as? [String: Any]
            else { continue }
            if let state = description[kIOPSPowerSourceStateKey as String] as? String {
                source = state == (kIOPSACPowerValue as String) ? .externalPower : .battery
            }
            if let current = description[kIOPSCurrentCapacityKey as String] as? NSNumber,
               let maximum = description[kIOPSMaxCapacityKey as String] as? NSNumber,
               maximum.doubleValue > 0 {
                batteryLevel = min(max(current.doubleValue / maximum.doubleValue * 100, 0), 100)
            }
            if batteryLevel != nil { break }
        }
        update { value in
            value.batteryLevelPercent = batteryLevel
            value.powerSource = source ?? fallbackSource
        }
    }

    private func startThermalObservation() {
        update { $0.thermalState = SystemThermalSeverity(ProcessInfo.processInfo.thermalState) }
        NotificationCenter.default.publisher(for: ProcessInfo.thermalStateDidChangeNotification)
            .receive(on: RunLoop.main)
            .sink { @Sendable [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.update {
                        $0.thermalState = SystemThermalSeverity(ProcessInfo.processInfo.thermalState)
                    }
                }
            }
            .store(in: &cancellables)
    }

    private func startMemoryPressureObservation() {
        update { $0.memoryPressure = .normal }
        let source = DispatchSource.makeMemoryPressureSource(
            eventMask: [.normal, .warning, .critical],
            queue: .main
        )
        source.setEventHandler { [weak self, weak source] in
            guard let flags = source?.data else { return }
            Task { @MainActor in
                self?.update { snapshot in
                    if flags.contains(.critical) {
                        snapshot.memoryPressure = .critical
                    } else if flags.contains(.warning) {
                        snapshot.memoryPressure = .warning
                    } else {
                        snapshot.memoryPressure = .normal
                    }
                }
            }
        }
        source.resume()
        memoryPressureSource = source
    }

    private func startStorageObservation() {
        refreshStorageState()
        storageTimer = Timer.scheduledTimer(withTimeInterval: 300, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.refreshStorageState() }
        }
        storageTimer?.tolerance = 45
    }

    private func refreshStorageState() {
        guard demand.contains(.storage) else { return }
        let values = try? URL(fileURLWithPath: "/", isDirectory: true).resourceValues(
            forKeys: [.volumeAvailableCapacityForImportantUsageKey]
        )
        update { $0.freeStorageBytes = values?.volumeAvailableCapacityForImportantUsage }
    }

    private func startNetworkObservation() {
        let monitor = NWPathMonitor()
        monitor.pathUpdateHandler = { [weak self] path in
            let available = path.status == .satisfied
            let interfaceClass: SystemNetworkInterfaceClass
            if !available {
                interfaceClass = .unavailable
            } else if path.usesInterfaceType(.wifi) {
                interfaceClass = .wifi
            } else if path.usesInterfaceType(.wiredEthernet) {
                interfaceClass = .wiredEthernet
            } else if path.usesInterfaceType(.cellular) {
                interfaceClass = .cellular
            } else if path.usesInterfaceType(.loopback) {
                interfaceClass = .loopback
            } else {
                interfaceClass = .other
            }
            Task { @MainActor in
                self?.update {
                    $0.networkAvailable = available
                    $0.networkInterfaceClass = interfaceClass
                }
            }
        }
        monitor.start(queue: DispatchQueue(label: "de.vossmedien.DisplayPilot.system-health.network", qos: .utility))
        networkMonitor = monitor
    }

    private func update(_ mutation: (inout SystemHealthSnapshot) -> Void) {
        var next = snapshot
        mutation(&next)
        next.updatedAt = snapshot.updatedAt
        guard next != snapshot else { return }
        next.updatedAt = Date()
        snapshot = next
        publish(force: false)
    }

    private func publish(force: Bool) {
        guard force || !demand.isEmpty else { return }
        onUpdate?(snapshot)
    }
}
