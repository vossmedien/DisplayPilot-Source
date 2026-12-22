import Foundation

/// The services behind the three quick shortcuts. Creating them touches no hardware.
@MainActor
final class QuickActions {
    let feedback: any QuickActionFeedbackPresenting
    let outputSwitcher: AudioOutputSwitcher
    let microphone: MicrophoneMuteController
    let plainTextPaste: PlainTextPasteService

    init(
        feedback: any QuickActionFeedbackPresenting,
        outputSwitcher: AudioOutputSwitcher,
        microphone: MicrophoneMuteController,
        plainTextPaste: PlainTextPasteService
    ) {
        self.feedback = feedback
        self.outputSwitcher = outputSwitcher
        self.microphone = microphone
        self.plainTextPaste = plainTextPaste
    }

    convenience init() {
        let feedback = QuickActionToast()
        self.init(
            feedback: feedback,
            outputSwitcher: AudioOutputSwitcher(
                hardware: CoreAudioOutputSwitchingHardware(),
                feedback: feedback,
                isPlayingOnSeveralDevices: {
                    let store = MultiOutputAudioStore.shared
                    return store.isActive || store.isWorking || store.isCalibrating
                }
            ),
            microphone: MicrophoneMuteController(hardware: CoreAudioMicrophoneHardware(), feedback: feedback),
            plainTextPaste: PlainTextPasteService(feedback: feedback)
        )
    }
}
