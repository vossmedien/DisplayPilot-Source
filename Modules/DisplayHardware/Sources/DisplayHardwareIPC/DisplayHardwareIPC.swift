import Foundation

public enum DisplayHardwareOperation: String, Codable, Sendable {
    case setVCP
    case getVCP
    case probeVCPWrite
    case restoreVCPIfMatching
    case getInputSource
    case probeDisplay
    case getNativeBrightness
    case setNativeBrightness
}

public enum DisplayHardwarePriority: Int, Codable, Comparable, Sendable {
    case maintenance = 0
    case userInitiated = 1

    public static func < (lhs: DisplayHardwarePriority, rhs: DisplayHardwarePriority) -> Bool {
        lhs.rawValue < rhs.rawValue
    }
}

public enum DisplayHardwareProbeRestoreDecision: Equatable, Sendable {
    case restoreOriginal
    case alreadyOriginal
    case preserveExternalValue
    case unverifiable
}

public enum DisplayHardwareProbeRestorePolicy {
    public static func decision(
        readSucceeded: Bool,
        currentValue: UInt16,
        originalValue: UInt16,
        probeValue: UInt16
    ) -> DisplayHardwareProbeRestoreDecision {
        guard readSucceeded else { return .unverifiable }
        if currentValue == probeValue { return .restoreOriginal }
        if currentValue == originalValue { return .alreadyOriginal }
        return .preserveExternalValue
    }
}

public struct DisplayHardwareRequest: Codable, Equatable, Sendable {
    public let id: UUID
    public let operation: DisplayHardwareOperation
    public let priority: DisplayHardwarePriority
    public let busIdentifier: String
    public let vendorID: UInt32?
    public let productID: UInt32?
    public let serialNumber: UInt32?
    public let displayID: UInt32?
    public let feature: UInt8?
    public let value: UInt16?
    public let probeValue: UInt16?
    public let settleNanoseconds: UInt64?
    public let brightness: Float?
    public let coalescingKey: String?

    public init(
        id: UUID = UUID(),
        operation: DisplayHardwareOperation,
        priority: DisplayHardwarePriority,
        busIdentifier: String,
        vendorID: UInt32? = nil,
        productID: UInt32? = nil,
        serialNumber: UInt32? = nil,
        displayID: UInt32? = nil,
        feature: UInt8? = nil,
        value: UInt16? = nil,
        probeValue: UInt16? = nil,
        settleNanoseconds: UInt64? = nil,
        brightness: Float? = nil,
        coalescingKey: String? = nil
    ) {
        self.id = id
        self.operation = operation
        self.priority = priority
        self.busIdentifier = busIdentifier
        self.vendorID = vendorID
        self.productID = productID
        self.serialNumber = serialNumber
        self.displayID = displayID
        self.feature = feature
        self.value = value
        self.probeValue = probeValue
        self.settleNanoseconds = settleNanoseconds
        self.brightness = brightness
        self.coalescingKey = coalescingKey
    }

    public var isWrite: Bool {
        writeCost > 0
    }

    public var isProbe: Bool {
        operation == .probeDisplay || operation == .probeVCPWrite
    }

    public var isRecoveryRestore: Bool {
        operation == .restoreVCPIfMatching
    }

    public var writeCost: Int {
        switch operation {
        case .setVCP, .setNativeBrightness, .restoreVCPIfMatching: 1
        case .probeVCPWrite: 2
        default: 0
        }
    }
}

public struct DisplayHardwareResponse: Codable, Equatable, Sendable {
    public let requestID: UUID
    public let status: Int32
    public let currentValue: UInt16?
    public let maximumValue: UInt16?
    public let probeValue: UInt16?
    public let restoredValue: UInt16?
    public let restoreStatus: Int32?
    public let busCount: UInt32?
    public let brightness: Float?

    public init(
        requestID: UUID,
        status: Int32,
        currentValue: UInt16? = nil,
        maximumValue: UInt16? = nil,
        probeValue: UInt16? = nil,
        restoredValue: UInt16? = nil,
        restoreStatus: Int32? = nil,
        busCount: UInt32? = nil,
        brightness: Float? = nil
    ) {
        self.requestID = requestID
        self.status = status
        self.currentValue = currentValue
        self.maximumValue = maximumValue
        self.probeValue = probeValue
        self.restoredValue = restoredValue
        self.restoreStatus = restoreStatus
        self.busCount = busCount
        self.brightness = brightness
    }
}

public enum DisplayHardwareIPCCodec {
    public static func encode<T: Encodable>(_ value: T) throws -> Data {
        try JSONEncoder().encode(value)
    }

    public static func decode<T: Decodable>(_ type: T.Type, from data: Data) throws -> T {
        try JSONDecoder().decode(type, from: data)
    }
}

@objc public protocol DisplayHardwareXPCProtocol {
    func perform(_ requestData: Data, withReply reply: @escaping (Data) -> Void)
    func health(withReply reply: @escaping (Int32) -> Void)
}
