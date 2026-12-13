import Foundation

enum WindowSnapSpatialZone: String, CaseIterable, Identifiable, Sendable {
    case topLeft
    case top
    case topRight
    case left
    case center
    case right
    case bottomLeft
    case bottom
    case bottomRight

    var id: String { rawValue }

    var action: WindowSnapAction {
        switch self {
        case .topLeft: .topLeftQuarter
        case .top: .topHalf
        case .topRight: .topRightQuarter
        case .left: .leftHalf
        case .center: .center
        case .right: .rightHalf
        case .bottomLeft: .bottomLeftQuarter
        case .bottom: .bottomHalf
        case .bottomRight: .bottomRightQuarter
        }
    }

    var title: String { action.title }
    var systemImage: String { action.symbolName }

    static let rows: [[WindowSnapSpatialZone]] = [
        [.topLeft, .top, .topRight],
        [.left, .center, .right],
        [.bottomLeft, .bottom, .bottomRight]
    ]
}
