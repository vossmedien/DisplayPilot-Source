import Foundation

struct DDCBridgeReadResult: Sendable {
    let status: Int32
    let currentValue: UInt16
    let maximumValue: UInt16
}

struct DDCBridgeInputResult: Sendable {
    let status: Int32
    let source: UInt16
}

struct DDCBridgeProbeResult: Sendable {
    let status: Int32
    let probedValue: UInt16?
    let restoreStatus: Int32
    let restoredValue: UInt16?
}

protocol DDCBridgeClient: Sendable {
    func setVCPFeature(
        busIdentifier: String,
        vendorID: UInt32,
        productID: UInt32,
        serialNumber: UInt32,
        feature: UInt8,
        value: UInt16
    ) async -> Int32
    func getVCPFeatureWithMax(
        busIdentifier: String,
        vendorID: UInt32,
        productID: UInt32,
        serialNumber: UInt32,
        feature: UInt8
    ) async -> DDCBridgeReadResult
    func probeVCPWrite(
        busIdentifier: String,
        vendorID: UInt32,
        productID: UInt32,
        serialNumber: UInt32,
        feature: UInt8,
        originalValue: UInt16,
        probeValue: UInt16,
        settleNanoseconds: UInt64
    ) async -> DDCBridgeProbeResult
    func getInputSource(
        busIdentifier: String,
        vendorID: UInt32,
        productID: UInt32,
        serialNumber: UInt32
    ) async -> DDCBridgeInputResult
    func probeDisplay(
        busIdentifier: String,
        vendorID: UInt32,
        productID: UInt32,
        serialNumber: UInt32
    ) async -> (status: Int32, busCount: UInt32)
}
