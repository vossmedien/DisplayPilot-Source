import AppKit

extension StatusBarController {
    func targetPointRightOfStatusItem() -> CGPoint? {
        guard let window = statusItem.button?.window else { return nil }
        let appKitPoint = CGPoint(x: window.frame.maxX + 14, y: window.frame.midY)
        return WindowDragSnapCoordinateMapper.quartzPoint(
            fromAppKit: appKitPoint,
            geometries: WindowDragSnapScreenGeometry.current()
        )
    }
}
