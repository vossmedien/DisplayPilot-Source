public enum DisplayHardwareStatus {
    public static let success: Int32 = 0
    public static let displayNotFound: Int32 = -1001
    public static let framebufferNotFound: Int32 = -1002
    public static let noI2CBus: Int32 = -1003
    public static let interfaceOpenFailed: Int32 = -1004
    public static let sendFailed: Int32 = -1005
    public static let requestFailed: Int32 = -1006
    public static let invalidArgument: Int32 = -1007
    public static let avServiceNotFound: Int32 = -1008
    public static let avServiceSendFailed: Int32 = -1009
    public static let malformedReply: Int32 = -1010
    public static let unsupportedVCP: Int32 = -1011
    public static let checksumFailed: Int32 = -1012
    public static let workerTimedOut: Int32 = -1013
    public static let busQuarantined: Int32 = -1014
    public static let workerSuspended: Int32 = -1015
    public static let workerUnavailable: Int32 = -1016
    public static let operationSuperseded: Int32 = -1017
}
