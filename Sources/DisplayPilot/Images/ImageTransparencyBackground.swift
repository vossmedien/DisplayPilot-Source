import SwiftUI

struct ImageTransparencyBackground: View {
    var body: some View {
        Canvas { context, size in
            let cell: CGFloat = 12
            for row in 0..<Int(ceil(size.height / cell)) {
                for column in 0..<Int(ceil(size.width / cell)) where (row + column).isMultiple(of: 2) {
                    let rect = CGRect(x: CGFloat(column) * cell, y: CGFloat(row) * cell, width: cell, height: cell)
                    context.fill(Path(rect), with: .color(.gray.opacity(0.12)))
                }
            }
        }
        .background(.background).allowsHitTesting(false).accessibilityHidden(true)
    }
}
