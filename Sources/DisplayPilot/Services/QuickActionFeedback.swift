import Foundation

@MainActor
protocol QuickActionFeedbackPresenting: AnyObject {
    func show(title: String, message: String, isFailure: Bool)
}

/// Short on-screen note for the quick shortcuts, reusing the capture toast.
@MainActor
final class QuickActionToast: QuickActionFeedbackPresenting {
    private lazy var toast = ScreenTextCaptureToastPanelController()

    func show(title: String, message: String, isFailure: Bool) {
        if isFailure {
            toast.showFailure(title: title, message: message)
        } else {
            toast.showNotice(title: title, message: message)
        }
        toast.announce("\(title). \(message)")
    }
}
