import DisplayHardwareIPC
import DisplayPilotDDC
import Foundation

extension DisplayHardwareWorker {
    static func probeVCPWrite(_ request: DisplayHardwareRequest) -> DisplayHardwareResponse {
        guard let descriptor = request.ddcDescriptor,
              let feature = request.feature,
              let original = request.value,
              let target = request.probeValue,
              original != target
        else { return invalid(request) }

        let initial = readVCP(descriptor: descriptor, feature: feature)
        guard initial.status == DPDDCStatusSuccess else {
            return response(request, status: initial.status, initial: initial)
        }
        guard initial.current == original else {
            return response(
                request,
                status: Int32(DPDDCStatusOperationSuperseded),
                initial: initial,
                restoreStatus: Int32(DPDDCStatusSuccess),
                restored: initial.current
            )
        }
        let setStatus = setVCP(descriptor: descriptor, feature: feature, value: target)
        sleep(request.settleNanoseconds)
        let changed = readVCP(descriptor: descriptor, feature: feature)
        switch DisplayHardwareProbeRestorePolicy.decision(
            readSucceeded: changed.status == DPDDCStatusSuccess,
            currentValue: changed.current,
            originalValue: original,
            probeValue: target
        ) {
        case .unverifiable:
            return response(
                request,
                status: firstFailure(setStatus, changed.status),
                initial: initial,
                restoreStatus: changed.status
            )
        case .preserveExternalValue:
            return response(
                request,
                status: Int32(DPDDCStatusOperationSuperseded),
                initial: initial,
                probe: changed.current,
                restoreStatus: Int32(DPDDCStatusOperationSuperseded),
                restored: changed.current
            )
        case .alreadyOriginal:
            return response(
                request,
                status: firstFailure(setStatus, changed.status),
                initial: initial,
                probe: changed.current,
                restoreStatus: Int32(DPDDCStatusSuccess),
                restored: changed.current
            )
        case .restoreOriginal:
            break
        }
        let beforeRestore = readVCP(descriptor: descriptor, feature: feature)
        guard beforeRestore.status == DPDDCStatusSuccess else {
            return response(
                request,
                status: beforeRestore.status,
                initial: initial,
                probe: changed.current,
                restoreStatus: beforeRestore.status
            )
        }
        if beforeRestore.current != target {
            let external = beforeRestore.current != original
            return response(
                request,
                status: external ? Int32(DPDDCStatusOperationSuperseded) : setStatus,
                initial: initial,
                probe: changed.current,
                restoreStatus: external ? Int32(DPDDCStatusOperationSuperseded) : 0,
                restored: beforeRestore.current
            )
        }
        let restoreSetStatus = setVCP(descriptor: descriptor, feature: feature, value: original)
        sleep(request.settleNanoseconds)
        let restored = readVCP(descriptor: descriptor, feature: feature)
        let restoreStatus = confirmedRestoreStatus(
            setStatus: restoreSetStatus,
            read: restored,
            expected: original
        )
        let operationStatus = firstFailure(setStatus, changed.status, restoreStatus)
        return response(
            request,
            status: operationStatus,
            initial: initial,
            probe: changed.status == DPDDCStatusSuccess ? changed.current : nil,
            restoreStatus: restoreStatus,
            restored: restored.status == DPDDCStatusSuccess ? restored.current : nil
        )
    }
    static func restoreVCPIfMatching(
        _ request: DisplayHardwareRequest
    ) -> DisplayHardwareResponse {
        guard let descriptor = request.ddcDescriptor,
              let feature = request.feature,
              let original = request.value,
              let target = request.probeValue
        else { return invalid(request) }

        let current = readVCP(descriptor: descriptor, feature: feature)
        guard current.status == DPDDCStatusSuccess else {
            return response(
                request,
                status: current.status,
                initial: current,
                restoreStatus: current.status
            )
        }
        switch DisplayHardwareProbeRestorePolicy.decision(
            readSucceeded: true,
            currentValue: current.current,
            originalValue: original,
            probeValue: target
        ) {
        case .alreadyOriginal:
            return response(
                request,
                status: Int32(DPDDCStatusSuccess),
                initial: current,
                restoreStatus: Int32(DPDDCStatusSuccess),
                restored: current.current
            )
        case .preserveExternalValue:
            return response(
                request,
                status: Int32(DPDDCStatusSuccess),
                initial: current,
                restoreStatus: Int32(DPDDCStatusOperationSuperseded),
                restored: current.current
            )
        case .restoreOriginal:
            break
        case .unverifiable:
            return invalid(request)
        }

        let setStatus = setVCP(descriptor: descriptor, feature: feature, value: original)
        sleep(request.settleNanoseconds)
        let restored = readVCP(descriptor: descriptor, feature: feature)
        let restoreStatus = confirmedRestoreStatus(
            setStatus: setStatus,
            read: restored,
            expected: original
        )
        return response(
            request,
            status: restoreStatus,
            initial: current,
            restoreStatus: restoreStatus,
            restored: restored.status == DPDDCStatusSuccess ? restored.current : nil
        )
    }
}

private extension DisplayHardwareWorker {
    typealias VCPRead = (status: Int32, current: UInt16, maximum: UInt16)
    typealias Descriptor = (vendorID: UInt32, productID: UInt32, serialNumber: UInt32)

    static func readVCP(descriptor: Descriptor, feature: UInt8) -> VCPRead {
        var current: UInt16 = 0
        var maximum: UInt16 = 0
        let status = DPDDCGetVCPFeatureWithMax(
            descriptor.vendorID,
            descriptor.productID,
            descriptor.serialNumber,
            feature,
            &current,
            &maximum
        )
        return (status, current, maximum)
    }

    static func setVCP(
        descriptor: Descriptor,
        feature: UInt8,
        value: UInt16
    ) -> Int32 {
        DPDDCSetVCPFeature(
            descriptor.vendorID,
            descriptor.productID,
            descriptor.serialNumber,
            feature,
            value
        )
    }

    static func sleep(_ nanoseconds: UInt64?) {
        let bounded = min(nanoseconds ?? 0, 750_000_000)
        guard bounded > 0 else { return }
        Thread.sleep(forTimeInterval: Double(bounded) / 1_000_000_000)
    }

    static func confirmedRestoreStatus(
        setStatus: Int32,
        read: VCPRead,
        expected: UInt16
    ) -> Int32 {
        guard setStatus == DPDDCStatusSuccess else { return setStatus }
        guard read.status == DPDDCStatusSuccess else { return read.status }
        return read.current == expected
            ? Int32(DPDDCStatusSuccess)
            : Int32(DPDDCStatusRequestFailed)
    }

    static func firstFailure(_ statuses: Int32...) -> Int32 {
        statuses.first { $0 != DPDDCStatusSuccess } ?? Int32(DPDDCStatusSuccess)
    }

    static func response(
        _ request: DisplayHardwareRequest,
        status: Int32,
        initial: VCPRead,
        probe: UInt16? = nil,
        restoreStatus: Int32? = nil,
        restored: UInt16? = nil
    ) -> DisplayHardwareResponse {
        DisplayHardwareResponse(
            requestID: request.id,
            status: status,
            currentValue: initial.current,
            maximumValue: initial.maximum,
            probeValue: probe,
            restoredValue: restored,
            restoreStatus: restoreStatus
        )
    }
}
