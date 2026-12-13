import LicenseCore

enum ExtensionProductAccessPolicy {
    static func capability(
        extensionID: DisplayPilotExtensionID,
        commandID: ExtensionCommandID
    ) -> ProductCapability {
        if extensionID == .screenRecorder,
           commandID == .openRecorder ||
            commandID == .pauseOrResumeRecording ||
            commandID == .stopRecording {
            return .readExistingData
        }
        if extensionID == .finderCutPaste,
           commandID == .cancelFinderCutPaste {
            return .readExistingData
        }
        return .createRecording
    }

    @MainActor
    static func allowsBackgroundRuntime(
        extensionID: DisplayPilotExtensionID,
        productAccessProvider: @MainActor (ProductCapability) -> Bool
    ) -> Bool {
        guard extensionID == .finderCutPaste else { return true }
        return productAccessProvider(.createRecording)
    }
}
