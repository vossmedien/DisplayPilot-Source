import CoreGraphics

@MainActor
extension ScreenSelectionCoordinator {
    func prewarm() {
        panelCache.prewarm()
    }

    func selectPoint(
        onHover: PointHoverHandler? = nil,
        onCommit: PointCommitHandler? = nil,
        onPrepared: (@MainActor @Sendable () -> Void)? = nil
    ) async throws -> ScreenSelectionResult {
        try await begin(mode: .point, onHover: onHover, onCommit: onCommit, onPrepared: onPrepared)
    }

    func selectRegion(
        frozenImages: [CGDirectDisplayID: CGImage] = [:], windows: [ScreenSelectionWindowTarget] = []
    ) async throws -> ScreenSelectionResult {
        try await begin(mode: .region, onHover: nil, onCommit: nil, frozenImages: frozenImages, windows: windows)
    }
}
