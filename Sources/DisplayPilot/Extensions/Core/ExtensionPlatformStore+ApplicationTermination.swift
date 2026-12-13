@MainActor
extension ExtensionPlatformStore {
    func prepareForApplicationTermination() async -> Bool {
        await screenRecorderController.prepareForApplicationTermination()
    }
}
