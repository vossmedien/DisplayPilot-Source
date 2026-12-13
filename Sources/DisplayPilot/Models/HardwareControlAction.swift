import Foundation

struct HardwareControlAction {
    let symbolName: String
    let help: String
    let isActive: Bool
    let isDisabled: Bool
    let action: () -> Void

    init(
        symbolName: String,
        help: String,
        isActive: Bool = false,
        isDisabled: Bool = false,
        action: @escaping () -> Void
    ) {
        self.symbolName = symbolName
        self.help = help
        self.isActive = isActive
        self.isDisabled = isDisabled
        self.action = action
    }
}
