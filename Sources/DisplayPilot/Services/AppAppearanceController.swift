import AppKit

@MainActor
enum AppAppearanceController {
    static func apply(_ appearance: AppAppearance, to application: NSApplication = .shared) {
        application.appearance = appearance.nsAppearance
    }
}

private extension AppAppearance {
    var nsAppearance: NSAppearance? {
        switch self {
        case .system:
            nil
        case .light:
            NSAppearance(named: .aqua)
        case .dark:
            NSAppearance(named: .darkAqua)
        }
    }
}
