import CoreGraphics

struct NativeDisplayApplyPlanItem: Equatable, Sendable {
    let displayID: CGDirectDisplayID
    let isEnabled: Bool
    let origin: CGPoint
}

enum NativeDisplayApplyPlanner {
    static func plan(
        onlineDisplays: [CGDirectDisplayID],
        builtInID: CGDirectDisplayID,
        activeExternalDisplayIDs: Set<CGDirectDisplayID>,
        widthForDisplay: (CGDirectDisplayID) -> CGFloat
    ) -> [NativeDisplayApplyPlanItem] {
        var nextOriginX = widthForDisplay(builtInID).rounded()

        return onlineDisplays.map { displayID in
            if displayID == builtInID {
                return NativeDisplayApplyPlanItem(
                    displayID: displayID,
                    isEnabled: true,
                    origin: CGPoint(x: 0, y: 0)
                )
            }

            guard activeExternalDisplayIDs.contains(displayID) else {
                return NativeDisplayApplyPlanItem(
                    displayID: displayID,
                    isEnabled: false,
                    origin: .zero
                )
            }

            let origin = CGPoint(x: nextOriginX, y: 0)
            nextOriginX += widthForDisplay(displayID).rounded()
            return NativeDisplayApplyPlanItem(
                displayID: displayID,
                isEnabled: true,
                origin: origin
            )
        }
    }
}
