import Foundation

enum WindowSwitcherExclusionUndo: Equatable, Sendable {
    case application(bundleIdentifier: String)
    case sessionWindow(WindowSwitcherSessionWindowIdentity)
}
