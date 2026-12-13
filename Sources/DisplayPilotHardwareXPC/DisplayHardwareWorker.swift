import DisplayHardwareIPC
import DisplayPilotDDC
import Foundation

final class HardwareBusQueueRegistry: @unchecked Sendable {
    private let lock = NSLock()
    private var queues: [String: DispatchQueue] = [:]

    func queue(for identifier: String) -> DispatchQueue {
        lock.lock()
        defer { lock.unlock() }
        if let existing = queues[identifier] {
            return existing
        }
        let queue = DispatchQueue(
            label: "de.vossmedien.DisplayPilot.HardwareXPC.bus",
            qos: .userInitiated
        )
        queues[identifier] = queue
        return queue
    }
}

private final class HardwareReplyBox: @unchecked Sendable {
    let reply: (Data) -> Void

    init(_ reply: @escaping (Data) -> Void) {
        self.reply = reply
    }
}

final class DisplayHardwareWorker: NSObject, DisplayHardwareXPCProtocol, @unchecked Sendable {
    private let queues: HardwareBusQueueRegistry

    init(queues: HardwareBusQueueRegistry) {
        self.queues = queues
    }

    func perform(_ requestData: Data, withReply reply: @escaping (Data) -> Void) {
        guard let request = try? DisplayHardwareIPCCodec.decode(
            DisplayHardwareRequest.self,
            from: requestData
        ) else {
            reply(Data())
            return
        }
        let replyBox = HardwareReplyBox(reply)
        queues.queue(for: request.busIdentifier).async {
            let response = Self.execute(request)
            let data = (try? DisplayHardwareIPCCodec.encode(response)) ?? Data()
            replyBox.reply(data)
        }
    }

    func health(withReply reply: @escaping (Int32) -> Void) {
        reply(getpid())
    }

    static func execute(_ request: DisplayHardwareRequest) -> DisplayHardwareResponse {
        switch request.operation {
        case .setVCP:
            guard let descriptor = request.ddcDescriptor,
                  let feature = request.feature,
                  let value = request.value
            else { return invalid(request) }
            let status = DPDDCSetVCPFeature(
                descriptor.vendorID,
                descriptor.productID,
                descriptor.serialNumber,
                feature,
                value
            )
            return DisplayHardwareResponse(requestID: request.id, status: status)
        case .getVCP:
            guard let descriptor = request.ddcDescriptor,
                  let feature = request.feature
            else { return invalid(request) }
            var currentValue: UInt16 = 0
            var maximumValue: UInt16 = 0
            let status = DPDDCGetVCPFeatureWithMax(
                descriptor.vendorID,
                descriptor.productID,
                descriptor.serialNumber,
                feature,
                &currentValue,
                &maximumValue
            )
            return DisplayHardwareResponse(
                requestID: request.id,
                status: status,
                currentValue: currentValue,
                maximumValue: maximumValue
            )
        case .probeVCPWrite:
            return probeVCPWrite(request)
        case .restoreVCPIfMatching:
            return restoreVCPIfMatching(request)
        case .getInputSource:
            guard let descriptor = request.ddcDescriptor else { return invalid(request) }
            var source: UInt16 = 0
            let status = DPDDCGetInputSource(
                descriptor.vendorID,
                descriptor.productID,
                descriptor.serialNumber,
                &source
            )
            return DisplayHardwareResponse(
                requestID: request.id,
                status: status,
                currentValue: source
            )
        case .probeDisplay:
            guard let descriptor = request.ddcDescriptor else { return invalid(request) }
            var busCount: UInt32 = 0
            let status = DPDDCProbeDisplay(
                descriptor.vendorID,
                descriptor.productID,
                descriptor.serialNumber,
                &busCount
            )
            return DisplayHardwareResponse(
                requestID: request.id,
                status: status,
                busCount: busCount
            )
        case .getNativeBrightness:
            guard let displayID = request.displayID else { return invalid(request) }
            var brightness: Float = 0
            let status = DPDisplayGetBrightness(displayID, &brightness)
            return DisplayHardwareResponse(
                requestID: request.id,
                status: status,
                brightness: brightness
            )
        case .setNativeBrightness:
            guard let displayID = request.displayID,
                  let brightness = request.brightness
            else { return invalid(request) }
            let status = DPDisplaySetBrightness(displayID, brightness)
            return DisplayHardwareResponse(requestID: request.id, status: status)
        }
    }

    static func invalid(_ request: DisplayHardwareRequest) -> DisplayHardwareResponse {
        DisplayHardwareResponse(
            requestID: request.id,
            status: Int32(DPDDCStatusInvalidArgument)
        )
    }
}

extension DisplayHardwareRequest {
    var ddcDescriptor: (vendorID: UInt32, productID: UInt32, serialNumber: UInt32)? {
        guard let vendorID, let productID, let serialNumber else {
            return nil
        }
        return (vendorID, productID, serialNumber)
    }
}
