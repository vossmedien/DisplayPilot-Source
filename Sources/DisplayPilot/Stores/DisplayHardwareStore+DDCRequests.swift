import Foundation

extension DisplayHardwareStore {
    func completeDDCControlRequest(controlID: String) {
        ddcControlWriteTasksByID[controlID] = nil
        ddcControlRequestIDByID[controlID] = nil
        ddcRollbackStateByControlID.removeValue(forKey: controlID)
        if workingControlID == controlID {
            workingControlID = nil
        }
    }
}
