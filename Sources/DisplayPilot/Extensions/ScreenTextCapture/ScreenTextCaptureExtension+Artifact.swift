extension ScreenTextCaptureExtension {
    func textArtifact(capture: CapturedScreenText, text: String) -> ExtensionTextArtifact {
        ExtensionTextArtifact(
            text: text,
            title: nil,
            classifications: capture.isCode ? [.code, .reference] : [.text],
            sourceDisplayID: String(capture.selection.displayID)
        )
    }
}
