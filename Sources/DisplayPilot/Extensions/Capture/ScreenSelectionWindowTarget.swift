import CoreGraphics

struct ScreenSelectionWindowTarget: Equatable, Sendable {
    let windowID: CGWindowID
    let processIdentifier: Int32
    let frame: CGRect
}

struct ScreenSelectionWindowCandidate: Equatable, Sendable {
    let target: ScreenSelectionWindowTarget
    let localRect: CGRect
}

protocol ExtensionWindowScreenCapturing: ExtensionScreenCapturing {
    func selectionWindows() async throws -> [ScreenSelectionWindowTarget]
    func capture(window: ScreenSelectionWindowTarget) async throws -> CGImage
}
