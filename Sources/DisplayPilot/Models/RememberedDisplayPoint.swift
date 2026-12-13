import CoreGraphics
import Foundation

struct RememberedDisplayPoint: Codable, Equatable, Sendable {
    var x: Int
    var y: Int

    init(x: Int, y: Int) {
        self.x = x
        self.y = y
    }

    init(_ point: CGPoint) {
        self.x = Int(point.x.rounded())
        self.y = Int(point.y.rounded())
    }

    var cgPoint: CGPoint {
        CGPoint(x: x, y: y)
    }
}
