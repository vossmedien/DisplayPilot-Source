import DisplayHardwareClient
import DisplayHardwareIPC
import Foundation
struct XPCDDCBridgeClient: DDCBridgeClient {
    let scheduler: DisplayHardwareScheduler
    init(scheduler: DisplayHardwareScheduler = DisplayHardwareClientRuntime.sharedScheduler) {
        self.scheduler = scheduler
    }

    func setVCPFeature(
        busIdentifier: String,
        vendorID: UInt32,
        productID: UInt32,
        serialNumber: UInt32,
        feature: UInt8,
        value: UInt16
    ) async -> Int32 {
        let coalescingKey = Self.coalescingKey(for: feature)
        let request = DisplayHardwareRequest(
            operation: .setVCP,
            priority: .userInitiated,
            busIdentifier: busIdentifier,
            vendorID: vendorID,
            productID: productID,
            serialNumber: serialNumber,
            feature: feature,
            value: value,
            coalescingKey: coalescingKey
        )
        return await status(for: request)
    }

    func getVCPFeatureWithMax(
        busIdentifier: String,
        vendorID: UInt32,
        productID: UInt32,
        serialNumber: UInt32,
        feature: UInt8
    ) async -> DDCBridgeReadResult {
        let request = DisplayHardwareRequest(
            operation: .getVCP,
            priority: .userInitiated,
            busIdentifier: busIdentifier,
            vendorID: vendorID,
            productID: productID,
            serialNumber: serialNumber,
            feature: feature
        )
        do {
            let response = try await scheduler.execute(request)
            return DDCBridgeReadResult(
                status: response.status,
                currentValue: response.currentValue ?? 0,
                maximumValue: response.maximumValue ?? 0
            )
        } catch {
            return DDCBridgeReadResult(
                status: Self.status(for: error),
                currentValue: 0,
                maximumValue: 0
            )
        }
    }

    func probeVCPWrite(
        busIdentifier: String,
        vendorID: UInt32,
        productID: UInt32,
        serialNumber: UInt32,
        feature: UInt8,
        originalValue: UInt16,
        probeValue: UInt16,
        settleNanoseconds: UInt64
    ) async -> DDCBridgeProbeResult {
        let request = DisplayHardwareRequest(
            operation: .probeVCPWrite,
            priority: .maintenance,
            busIdentifier: busIdentifier,
            vendorID: vendorID,
            productID: productID,
            serialNumber: serialNumber,
            feature: feature,
            value: originalValue,
            probeValue: probeValue,
            settleNanoseconds: settleNanoseconds
        )
        do {
            return Self.probeResult(from: try await scheduler.execute(request))
        } catch let error as DisplayHardwareSchedulerError {
            return DDCBridgeProbeResult(
                status: Self.status(for: error),
                probedValue: nil,
                restoreStatus: DisplayHardwareStatus.success,
                restoredValue: originalValue
            )
        } catch {
            let operationStatus = Self.status(for: error)
            let recovery = await Task.detached(priority: .high) {
                await self.recoverVCP(
                    busIdentifier: busIdentifier,
                    vendorID: vendorID,
                    productID: productID,
                    serialNumber: serialNumber,
                    feature: feature,
                    originalValue: originalValue,
                    probeValue: probeValue,
                    settleNanoseconds: settleNanoseconds
                )
            }.value
            return DDCBridgeProbeResult(
                status: operationStatus,
                probedValue: nil,
                restoreStatus: recovery.restoreStatus,
                restoredValue: recovery.restoredValue
            )
        }
    }

    func getInputSource(
        busIdentifier: String,
        vendorID: UInt32,
        productID: UInt32,
        serialNumber: UInt32
    ) async -> DDCBridgeInputResult {
        let request = DisplayHardwareRequest(
            operation: .getInputSource,
            priority: .userInitiated,
            busIdentifier: busIdentifier,
            vendorID: vendorID,
            productID: productID,
            serialNumber: serialNumber
        )
        do {
            let response = try await scheduler.execute(request)
            return DDCBridgeInputResult(
                status: response.status,
                source: response.currentValue ?? 0
            )
        } catch {
            return DDCBridgeInputResult(status: Self.status(for: error), source: 0)
        }
    }

    func probeDisplay(
        busIdentifier: String,
        vendorID: UInt32,
        productID: UInt32,
        serialNumber: UInt32
    ) async -> (status: Int32, busCount: UInt32) {
        let request = DisplayHardwareRequest(
            operation: .probeDisplay,
            priority: .maintenance,
            busIdentifier: busIdentifier,
            vendorID: vendorID,
            productID: productID,
            serialNumber: serialNumber
        )
        do {
            let response = try await scheduler.execute(request)
            return (response.status, response.busCount ?? 0)
        } catch {
            return (Self.status(for: error), 0)
        }
    }

    private func status(for request: DisplayHardwareRequest) async -> Int32 {
        do {
            return try await scheduler.execute(request).status
        } catch {
            return Self.status(for: error)
        }
    }

    private func recoverVCP(
        busIdentifier: String,
        vendorID: UInt32,
        productID: UInt32,
        serialNumber: UInt32,
        feature: UInt8,
        originalValue: UInt16,
        probeValue: UInt16,
        settleNanoseconds: UInt64
    ) async -> DDCBridgeProbeResult {
        let request = DisplayHardwareRequest(
            operation: .restoreVCPIfMatching,
            priority: .maintenance,
            busIdentifier: busIdentifier,
            vendorID: vendorID,
            productID: productID,
            serialNumber: serialNumber,
            feature: feature,
            value: originalValue,
            probeValue: probeValue,
            settleNanoseconds: settleNanoseconds
        )
        do {
            return Self.probeResult(from: try await scheduler.execute(request))
        } catch {
            let status = Self.status(for: error)
            return DDCBridgeProbeResult(
                status: status,
                probedValue: nil,
                restoreStatus: status,
                restoredValue: nil
            )
        }
    }

    private static func probeResult(
        from response: DisplayHardwareResponse
    ) -> DDCBridgeProbeResult {
        DDCBridgeProbeResult(
            status: response.status,
            probedValue: response.probeValue,
            restoreStatus: response.restoreStatus ?? response.status,
            restoredValue: response.restoredValue
        )
    }

    static func status(for error: Error) -> Int32 {
        switch error {
        case DisplayHardwareTransportError.timedOut:
            DisplayHardwareStatus.workerTimedOut
        case DisplayHardwareSchedulerError.quarantined:
            DisplayHardwareStatus.busQuarantined
        case DisplayHardwareSchedulerError.suspended:
            DisplayHardwareStatus.workerSuspended
        case DisplayHardwareSchedulerError.superseded:
            DisplayHardwareStatus.operationSuperseded
        default:
            DisplayHardwareStatus.workerUnavailable
        }
    }

    static func coalescingKey(for feature: UInt8) -> String? {
        [UInt8(0x10), 0x12, 0x62].contains(feature) ? "vcp-\(feature)" : nil
    }
}
