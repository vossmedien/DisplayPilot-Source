import Foundation

@MainActor
enum DisplayPopoverActionSequencer {
    static func perform(dismiss: () -> Void, action: () -> Void) {
        dismiss()
        action()
    }
}
